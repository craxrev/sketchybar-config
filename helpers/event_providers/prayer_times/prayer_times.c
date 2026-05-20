/*
 * prayer_times — one-shot helper that prints prayer times for yesterday's Isha,
 * today's six prayers, and tomorrow's Fajr as KEY=epoch lines on stdout.
 * Uses praytimes.c (PrayTimes.js port) for the astronomy.
 */

#include <ctype.h>
#include <libgen.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "praytimes.h"

/*-------------------- Custom presets (extensions to upstream) --------------------*/

static int local_method(const char* name, PtParams* out) {
    if (strcmp(name, "Tunisia") == 0) {
        PtParams p = {
            .fajr_angle      = 18.0,
            .maghrib_angle   = 1.0,
            .maghrib_minutes = 0.0,
            .isha_angle      = 18.0,
            .isha_minutes    = 0.0,
            .dhuhr_offset    = 0.0,
            .asr             = PT_ASR_STANDARD,
            .high_lats       = PT_HL_NIGHT_MIDDLE,
            .tune            = {0, 0, 0, 0, 0, 0, 0, 0},
        };
        p.tune[PT_FAJR]  = -1.0;
        p.tune[PT_DHUHR] = +7.0;
        p.tune[PT_ISHA]  = +1.0;
        *out = p;
        return 1;
    }
    return 0;
}

static int find_method(const char* name, PtParams* out) {
    return local_method(name, out) || pt_get_method(name, out);
}

/*-------------------- High-latitude rule mapping --------------------*/

static int parse_high_lat(const char* s, PtHighLats* out) {
    if (strcmp(s, "None") == 0)              { *out = PT_HL_NONE;         return 1; }
    if (strcmp(s, "NightMiddle") == 0)       { *out = PT_HL_NIGHT_MIDDLE; return 1; }
    if (strcmp(s, "OneSeventh") == 0 ||
        strcmp(s, "SeventhOfNight") == 0)    { *out = PT_HL_ONE_SEVENTH;  return 1; }
    if (strcmp(s, "AngleBased") == 0)        { *out = PT_HL_ANGLE_BASED;  return 1; }
    /* Legacy ITL names that don't map cleanly default to NightMiddle. */
    if (strcmp(s, "NearestLatitude") == 0 ||
        strcmp(s, "NearestGoodDay") == 0 ||
        strcmp(s, "MiddleOfNight") == 0)     { *out = PT_HL_NIGHT_MIDDLE; return 1; }
    return 0;
}

/*-------------------- Config loader (.env style) --------------------*/

static void fail(const char* fmt, const char* arg) {
    fprintf(stderr, "prayer_times: ");
    fprintf(stderr, fmt, arg);
    fprintf(stderr, "\n");
    exit(1);
}

static char* strip(char* s) {
    while (isspace((unsigned char)*s)) ++s;
    char* end = s + strlen(s);
    while (end > s && isspace((unsigned char)end[-1])) --end;
    *end = '\0';
    return s;
}

static void config_path(const char* argv0, char* buf, size_t buf_sz) {
    char path[4096];
    strncpy(path, argv0, sizeof path - 1);
    path[sizeof path - 1] = '\0';
    char* bin_dir = dirname(path);
    snprintf(buf, buf_sz, "%s/../config.env", bin_dir);
}

/*-------------------- Date arithmetic --------------------*/

static void date_add_days(int* y, int* m, int* d, int delta) {
    struct tm tm;
    memset(&tm, 0, sizeof tm);
    tm.tm_year = *y - 1900;
    tm.tm_mon  = *m - 1;
    tm.tm_mday = *d + delta;
    timegm(&tm);
    *y = tm.tm_year + 1900;
    *m = tm.tm_mon + 1;
    *d = tm.tm_mday;
}

/* Convert UTC hours since UTC midnight of (y, m, d) to epoch seconds. */
static long to_epoch(int y, int m, int d, double utc_hours) {
    struct tm tm;
    memset(&tm, 0, sizeof tm);
    tm.tm_year = y - 1900;
    tm.tm_mon  = m - 1;
    tm.tm_mday = d;
    time_t midnight = timegm(&tm);
    long epoch = (long)midnight + (long)(utc_hours * 3600.0 + (utc_hours >= 0 ? 0.5 : -0.5));
    /* Round to nearest minute (+30s then floor). */
    return (epoch + 30) / 60 * 60;
}

/*-------------------- Main --------------------*/

int main(int argc, char** argv) {
    char cfg_path[4096];
    config_path(argv[0], cfg_path, sizeof cfg_path);
    FILE* f = fopen(cfg_path, "r");
    if (!f) fail("cannot open %s — copy config.env.example to config.env", cfg_path);

    double lat = 0, lng = 0;
    char method_name[64] = "MuslimWorldLeague";
    char madhab_name[16] = "Shafi";
    char hilat_name[32]  = "NightMiddle";
    double user_tune[PT_COUNT] = {0};

    char line[512];
    while (fgets(line, sizeof line, f)) {
        char* p = strip(line);
        if (*p == '\0' || *p == '#') continue;

        char* eq = strchr(p, '=');
        if (!eq) continue;
        *eq = '\0';
        char* key = strip(p);
        char* val = strip(eq + 1);

        if      (!strcmp(key, "LAT"))            lat = strtod(val, NULL);
        else if (!strcmp(key, "LNG"))            lng = strtod(val, NULL);
        else if (!strcmp(key, "METHOD"))         snprintf(method_name, sizeof method_name, "%s", val);
        else if (!strcmp(key, "MADHAB"))         snprintf(madhab_name, sizeof madhab_name, "%s", val);
        else if (!strcmp(key, "HIGH_LATITUDE"))  snprintf(hilat_name,  sizeof hilat_name,  "%s", val);
        else if (!strcmp(key, "OFFSET_FAJR"))    user_tune[PT_FAJR]    = strtod(val, NULL);
        else if (!strcmp(key, "OFFSET_SUNRISE")) user_tune[PT_SUNRISE] = strtod(val, NULL);
        else if (!strcmp(key, "OFFSET_DHUHR"))   user_tune[PT_DHUHR]   = strtod(val, NULL);
        else if (!strcmp(key, "OFFSET_ASR"))     user_tune[PT_ASR]     = strtod(val, NULL);
        else if (!strcmp(key, "OFFSET_MAGHRIB")) user_tune[PT_MAGHRIB] = strtod(val, NULL);
        else if (!strcmp(key, "OFFSET_ISHA"))    user_tune[PT_ISHA]    = strtod(val, NULL);
    }
    fclose(f);

    PtParams params;
    if (!find_method(method_name, &params))
        fail("unknown method '%s'", method_name);

    if      (!strcmp(madhab_name, "Shafi"))  params.asr = PT_ASR_STANDARD;
    else if (!strcmp(madhab_name, "Hanafi")) params.asr = PT_ASR_HANAFI;
    else fail("unknown madhab '%s' (Shafi | Hanafi)", madhab_name);

    PtHighLats hl;
    if (!parse_high_lat(hilat_name, &hl))
        fail("unknown highLatitude '%s'", hilat_name);
    params.high_lats = hl;

    /* User offsets stack additively on top of any baked-in method tune. */
    for (int i = 0; i < PT_COUNT; i++)
        params.tune[i] += user_tune[i];

    /* Compute for yesterday/today/tomorrow in the user's local date. */
    time_t now_t = time(NULL);
    struct tm local = *localtime(&now_t);
    int ty = local.tm_year + 1900, tm = local.tm_mon + 1, td = local.tm_mday;
    int yy = ty, ym = tm, yd = td; date_add_days(&yy, &ym, &yd, -1);
    int my = ty, mm = tm, md = td; date_add_days(&my, &mm, &md, +1);

    PtTimes y_pt, t_pt, m_pt;
    pt_compute(lat, lng, yy, ym, yd, &params, &y_pt);
    pt_compute(lat, lng, ty, tm, td, &params, &t_pt);
    pt_compute(lat, lng, my, mm, md, &params, &m_pt);

    printf("Y_ISHA=%ld\n",    to_epoch(yy, ym, yd, y_pt.hours[PT_ISHA]));
    printf("T_FAJR=%ld\n",    to_epoch(ty, tm, td, t_pt.hours[PT_FAJR]));
    printf("T_SUNRISE=%ld\n", to_epoch(ty, tm, td, t_pt.hours[PT_SUNRISE]));
    printf("T_DHUHR=%ld\n",   to_epoch(ty, tm, td, t_pt.hours[PT_DHUHR]));
    printf("T_ASR=%ld\n",     to_epoch(ty, tm, td, t_pt.hours[PT_ASR]));
    printf("T_MAGHRIB=%ld\n", to_epoch(ty, tm, td, t_pt.hours[PT_MAGHRIB]));
    printf("T_ISHA=%ld\n",    to_epoch(ty, tm, td, t_pt.hours[PT_ISHA]));
    printf("TM_FAJR=%ld\n",   to_epoch(my, mm, md, m_pt.hours[PT_FAJR]));

    return 0;
}
