/*
 * prayer_times — one-shot helper that prints prayer times for yesterday's Isha,
 * today's six prayers, and tomorrow's Fajr as KEY=epoch lines on stdout.
 * Uses arabeyes-org/ITL (LGPL) for the astronomy.
 */

#include <ctype.h>
#include <errno.h>
#include <libgen.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "prayer.h"

typedef struct {
    int code;
    const char* name;
} StrEnum;

static const StrEnum METHODS[] = {
    { 1,  "Egyptian" },
    { 2,  "Karachi" },
    { 4,  "ISNA" },
    { 4,  "NorthAmerica" },
    { 5,  "MuslimWorldLeague" },
    { 6,  "UmmAlQura" },
    { 7,  "FixedIshaa" },
    { 8,  "EgyptianBis" },
    { 9,  "UmmAlQuraRamadan" },
    { 10, "MoonsightingCommittee" },
    { 11, "Morocco" },
    { 0, NULL }
};

static const StrEnum MADHABS[] = {
    { 1, "Shafi" },
    { 2, "Hanafi" },
    { 0, NULL }
};

static const StrEnum HIGH_LATS[] = {
    { 0,  "None" },
    { 3,  "NearestLatitude" },
    { 5,  "NearestGoodDay" },
    { 7,  "SeventhOfNight" },
    { 11, "MiddleOfNight" },
    { 15, "AngleBased" },
    { 0, NULL }
};

static int lookup_enum(const StrEnum* table, const char* name) {
    for (const StrEnum* e = table; e->name; ++e)
        if (strcmp(e->name, name) == 0) return e->code;
    return -1;
}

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
    /* Binary lives at <root>/bin/prayer_times; config sits at <root>/config.env. */
    char path[4096];
    strncpy(path, argv0, sizeof path - 1);
    path[sizeof path - 1] = '\0';
    char* bin_dir = dirname(path);
    snprintf(buf, buf_sz, "%s/../config.env", bin_dir);
}

static long prayer_epoch(const Date* d, const Prayer* p) {
    struct tm tm = {0};
    tm.tm_year = d->year - 1900;
    tm.tm_mon  = d->month - 1;
    tm.tm_mday = d->day;
    tm.tm_hour = p->hour;
    tm.tm_min  = p->minute;
    tm.tm_sec  = p->second;
    tm.tm_isdst = -1;
    return (long)mktime(&tm);
}

int main(int argc, char** argv) {
    char cfg[4096];
    config_path(argv[0], cfg, sizeof cfg);
    FILE* f = fopen(cfg, "r");
    if (!f) fail("cannot open %s — copy config.env.example to config.env", cfg);

    double lat = 0, lng = 0;
    char method_name[64] = "MuslimWorldLeague";
    char madhab_name[16] = "Shafi";
    char hilat_name[32]  = "NearestGoodDay";
    double off[6] = {0};  /* fajr, sunrise, dhuhr, asr, maghrib, isha — minutes */

    char line[512];
    while (fgets(line, sizeof line, f)) {
        char* p = strip(line);
        if (*p == '\0' || *p == '#') continue;

        char* eq = strchr(p, '=');
        if (!eq) continue;
        *eq = '\0';
        char* key = strip(p);
        char* val = strip(eq + 1);

        if      (strcmp(key, "LAT")            == 0) lat = strtod(val, NULL);
        else if (strcmp(key, "LNG")            == 0) lng = strtod(val, NULL);
        else if (strcmp(key, "METHOD")         == 0) snprintf(method_name, sizeof method_name, "%s", val);
        else if (strcmp(key, "MADHAB")         == 0) snprintf(madhab_name, sizeof madhab_name, "%s", val);
        else if (strcmp(key, "HIGH_LATITUDE")  == 0) snprintf(hilat_name,  sizeof hilat_name,  "%s", val);
        else if (strcmp(key, "OFFSET_FAJR")    == 0) off[0] = strtod(val, NULL);
        else if (strcmp(key, "OFFSET_SUNRISE") == 0) off[1] = strtod(val, NULL);
        else if (strcmp(key, "OFFSET_DHUHR")   == 0) off[2] = strtod(val, NULL);
        else if (strcmp(key, "OFFSET_ASR")     == 0) off[3] = strtod(val, NULL);
        else if (strcmp(key, "OFFSET_MAGHRIB") == 0) off[4] = strtod(val, NULL);
        else if (strcmp(key, "OFFSET_ISHA")    == 0) off[5] = strtod(val, NULL);
    }
    fclose(f);

    int method_code = lookup_enum(METHODS, method_name);
    if (method_code < 0) fail("unknown method '%s'", method_name);
    int madhab_code = lookup_enum(MADHABS, madhab_name);
    if (madhab_code < 0) fail("unknown madhab '%s'", madhab_name);
    int hilat_code = lookup_enum(HIGH_LATS, hilat_name);
    if (hilat_code < 0) fail("unknown highLatitude '%s'", hilat_name);

    time_t now_t = time(NULL);
    struct tm local = *localtime(&now_t);

    Location loc = {
        .degreeLat   = lat,
        .degreeLong  = lng,
        .gmtDiff     = local.tm_gmtoff / 3600.0,
        .dst         = 0,
        .seaLevel    = 0,
        .pressure    = 1010,
        .temperature = 10,
    };

    Method conf;
    getMethod(method_code, &conf);
    conf.mathhab = madhab_code;
    conf.round   = 0;
    conf.extreme = hilat_code;
    conf.offset  = 1;
    for (int i = 0; i < 6; ++i) conf.offList[i] = off[i];

    Date today  = { local.tm_mday, local.tm_mon + 1, local.tm_year + 1900 };

    time_t y_t = now_t - 86400, m_t = now_t + 86400;
    struct tm yest = *localtime(&y_t);
    struct tm tom  = *localtime(&m_t);
    Date yesterday = { yest.tm_mday, yest.tm_mon + 1, yest.tm_year + 1900 };
    Date tomorrow  = { tom.tm_mday,  tom.tm_mon + 1,  tom.tm_year + 1900 };

    Prayer y_p[6], t_p[6], m_p[6];
    getPrayerTimes(&loc, &conf, &yesterday, y_p);
    getPrayerTimes(&loc, &conf, &today,     t_p);
    getPrayerTimes(&loc, &conf, &tomorrow,  m_p);

    /* ptList indices: 0=Fajr, 1=Sunrise, 2=Dhuhr, 3=Asr, 4=Maghrib, 5=Isha */
    printf("Y_ISHA=%ld\n",     prayer_epoch(&yesterday, &y_p[5]));
    printf("T_FAJR=%ld\n",     prayer_epoch(&today,     &t_p[0]));
    printf("T_SUNRISE=%ld\n",  prayer_epoch(&today,     &t_p[1]));
    printf("T_DHUHR=%ld\n",    prayer_epoch(&today,     &t_p[2]));
    printf("T_ASR=%ld\n",      prayer_epoch(&today,     &t_p[3]));
    printf("T_MAGHRIB=%ld\n",  prayer_epoch(&today,     &t_p[4]));
    printf("T_ISHA=%ld\n",     prayer_epoch(&today,     &t_p[5]));
    printf("TM_FAJR=%ld\n",    prayer_epoch(&tomorrow,  &m_p[0]));

    return 0;
}
