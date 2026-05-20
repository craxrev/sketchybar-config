/*
 * praytimes.c — C port of PrayTimes.js v3.2 (MIT, Hamid Zarrabi-Zadeh).
 * praytimes.org. Math is preserved verbatim; only translated to C.
 */

#include "praytimes.h"

#include <math.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <time.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/*-------------------- Degree-based trig helpers --------------------*/

static double dtr(double d) { return d * M_PI / 180.0; }
static double rtd(double r) { return r * 180.0 / M_PI; }

static double dsin(double d) { return sin(dtr(d)); }
static double dcos(double d) { return cos(dtr(d)); }
static double dtan(double d) { return tan(dtr(d)); }

static double darcsin(double d) { return rtd(asin(d)); }
static double darccos(double d) { return rtd(acos(d)); }
static double darccot(double x) { return rtd(atan(1.0 / x)); }
static double darctan2(double y, double x) { return rtd(atan2(y, x)); }

/* Positive modulo: ((a % b) + b) % b */
static double mod_pos(double a, double b) {
    double r = fmod(a, b);
    return r < 0 ? r + b : r;
}

/*-------------------- Sun position (Meeus simplified) --------------------*/

typedef struct {
    double declination; /* degrees */
    double equation;    /* hours */
} SunPos;

/* D = days since J2000 (2000-01-01 12:00 UTC) for the moment evaluated. */
static SunPos sun_position(double D) {
    SunPos sp;
    double g = mod_pos(357.529 + 0.98560028 * D, 360.0);
    double q = mod_pos(280.459 + 0.98564736 * D, 360.0);
    double L = mod_pos(q + 1.915 * dsin(g) + 0.020 * dsin(2 * g), 360.0);
    double e = 23.439 - 0.00000036 * D;
    double RA = mod_pos(darctan2(dcos(e) * dsin(L), dcos(L)) / 15.0, 24.0);

    sp.declination = darcsin(dsin(e) * dsin(L));
    sp.equation = q / 15.0 - RA;
    return sp;
}

/*-------------------- Time-of-event solvers --------------------*/

/* Days since J2000 for the moment (D_base + time/24 - lng/360). */
static double D_at(double D_base, double lng, double time_hours) {
    return D_base + time_hours / 24.0 - lng / 360.0;
}

/* Local solar noon, in solar-local hours. */
static double mid_day_hours(double D_base, double lng, double time_hours) {
    SunPos sp = sun_position(D_at(D_base, lng, time_hours));
    return mod_pos(12.0 - sp.equation, 24.0);
}

/* Time (solar-local hours) when sun reaches `angle` deg below horizon.
   direction = -1 for morning events (Fajr, Sunrise), +1 for evening
   (Sunset, Maghrib, Isha, Asr). Returns NaN if sun never reaches it. */
static double angle_time(double D_base, double lat, double lng,
                         double angle, double time_hours, int direction) {
    SunPos sp = sun_position(D_at(D_base, lng, time_hours));
    double num   = -dsin(angle) - dsin(lat) * dsin(sp.declination);
    double denom = dcos(lat) * dcos(sp.declination);
    double cosArg = num / denom;
    if (cosArg > 1.0 || cosArg < -1.0) return NAN;
    double diff = darccos(cosArg) / 15.0;
    return mid_day_hours(D_base, lng, time_hours) + diff * direction;
}

/* Asr angle: sun depression at which shadow = shadow_factor + length. */
static double asr_angle(double D_base, double lat, double lng,
                        double time_hours, int shadow_factor) {
    SunPos sp = sun_position(D_at(D_base, lng, time_hours));
    return -darccot((double)shadow_factor + dtan(fabs(lat - sp.declination)));
}

/*-------------------- High-latitude adjustment --------------------*/

static double adjust_hl(double time, double base, double angle,
                        double night, int direction, PtHighLats rule) {
    if (rule == PT_HL_NONE) return time;
    double factor;
    switch (rule) {
        case PT_HL_NIGHT_MIDDLE: factor = 0.5; break;
        case PT_HL_ONE_SEVENTH:  factor = 1.0 / 7.0; break;
        case PT_HL_ANGLE_BASED:  factor = angle / 60.0; break;
        default:                 factor = 0.5;
    }
    double portion  = factor * night;
    double timeDiff = (time - base) * direction;
    if (isnan(time) || timeDiff > portion) {
        return base + portion * direction;
    }
    return time;
}

/*-------------------- UTC date -> days since epoch --------------------*/

static double utc_days_for_date(int year, int month, int day) {
    struct tm tm;
    memset(&tm, 0, sizeof tm);
    tm.tm_year = year - 1900;
    tm.tm_mon  = month - 1;
    tm.tm_mday = day;
    time_t t = timegm(&tm); /* macOS + Linux: UTC seconds for given UTC date */
    return (double)t / 86400.0;
}

/*-------------------- Public API --------------------*/

void pt_compute(double lat, double lng,
                int year, int month, int day,
                const PtParams* p,
                PtTimes* out) {
    /* PrayTimes.js: D = utcTime/864e5 - 10957.5 + time/24 - lng/360.
       utcTime/864e5 = days since 1970-01-01 UTC.
       10957.5 = days from 1970-01-01 to 2000-01-01 12:00 UTC (J2000). */
    double D_base = utc_days_for_date(year, month, day) - 10957.5;

    const double horizon = 0.833;
    const int sf = (p->asr == PT_ASR_HANAFI) ? 2 : 1;

    /* Seed values (solar-local hours), then one iteration. */
    double t[PT_COUNT];
    t[PT_FAJR]     = 5;
    t[PT_SUNRISE]  = 6;
    t[PT_DHUHR]    = 12;
    t[PT_ASR]      = 13;
    t[PT_SUNSET]   = 18;
    t[PT_MAGHRIB]  = 18;
    t[PT_ISHA]     = 18;
    t[PT_MIDNIGHT] = 24;

    double n[PT_COUNT];
    n[PT_FAJR]     = angle_time(D_base, lat, lng, p->fajr_angle, t[PT_FAJR], -1);
    n[PT_SUNRISE]  = angle_time(D_base, lat, lng, horizon, t[PT_SUNRISE], -1);
    n[PT_DHUHR]    = mid_day_hours(D_base, lng, t[PT_DHUHR]);
    n[PT_ASR]      = angle_time(D_base, lat, lng,
                                asr_angle(D_base, lat, lng, t[PT_ASR], sf),
                                t[PT_ASR], +1);
    n[PT_SUNSET]   = angle_time(D_base, lat, lng, horizon, t[PT_SUNSET], +1);
    n[PT_MAGHRIB]  = angle_time(D_base, lat, lng, p->maghrib_angle, t[PT_MAGHRIB], +1);
    n[PT_ISHA]     = angle_time(D_base, lat, lng, p->isha_angle, t[PT_ISHA], +1);
    n[PT_MIDNIGHT] = mid_day_hours(D_base, lng, 0) + 12;

    /* High-latitude adjustment for Fajr, Isha, Maghrib. */
    double night = 24.0 + n[PT_SUNRISE] - n[PT_SUNSET];
    n[PT_FAJR]    = adjust_hl(n[PT_FAJR],    n[PT_SUNRISE], p->fajr_angle,    night, -1, p->high_lats);
    n[PT_ISHA]    = adjust_hl(n[PT_ISHA],    n[PT_SUNSET],  p->isha_angle,    night, +1, p->high_lats);
    n[PT_MAGHRIB] = adjust_hl(n[PT_MAGHRIB], n[PT_SUNSET],  p->maghrib_angle, night, +1, p->high_lats);

    /* updateTimes: minute-based Maghrib/Isha overrides; Dhuhr offset. */
    if (p->maghrib_minutes > 0)
        n[PT_MAGHRIB] = n[PT_SUNSET] + p->maghrib_minutes / 60.0;
    if (p->isha_minutes > 0)
        n[PT_ISHA] = n[PT_MAGHRIB] + p->isha_minutes / 60.0;
    n[PT_DHUHR] += p->dhuhr_offset / 60.0;

    /* tuneTimes: per-prayer minute offsets. */
    for (int i = 0; i < PT_COUNT; i++)
        n[i] += p->tune[i] / 60.0;

    /* convertTimes: solar-local hours -> UTC hours (subtract lng/15). */
    for (int i = 0; i < PT_COUNT; i++)
        out->hours[i] = n[i] - lng / 15.0;
}

/*-------------------- Method presets (upstream PrayTimes.js v3.2) --------------------*/

static PtParams base_params(void) {
    PtParams p = {
        .fajr_angle      = 18.0,
        .maghrib_angle   = 0.0,
        .maghrib_minutes = 1.0,   /* PrayTimes.js defaults: maghrib = sunset + 1m */
        .isha_angle      = 14.0,  /* PrayTimes.js defaults: isha = 14 */
        .isha_minutes    = 0.0,
        .dhuhr_offset    = 0.0,
        .asr             = PT_ASR_STANDARD,
        .high_lats       = PT_HL_NIGHT_MIDDLE,
        .tune            = {0, 0, 0, 0, 0, 0, 0, 0},
    };
    return p;
}

int pt_get_method(const char* name, PtParams* out) {
    if (!name || !out) return 0;
    PtParams p = base_params();

    if (!strcmp(name, "MuslimWorldLeague") || !strcmp(name, "MWL")) {
        p.fajr_angle = 18.0; p.isha_angle = 17.0;
    } else if (!strcmp(name, "ISNA") || !strcmp(name, "NorthAmerica")) {
        p.fajr_angle = 15.0; p.isha_angle = 15.0;
    } else if (!strcmp(name, "Egyptian") || !strcmp(name, "Egypt")) {
        p.fajr_angle = 19.5; p.isha_angle = 17.5;
    } else if (!strcmp(name, "UmmAlQura") || !strcmp(name, "Makkah")) {
        p.fajr_angle = 18.5; p.isha_angle = 0.0; p.isha_minutes = 90.0;
    } else if (!strcmp(name, "Karachi")) {
        p.fajr_angle = 18.0; p.isha_angle = 18.0;
    } else if (!strcmp(name, "Tehran")) {
        p.fajr_angle = 17.7; p.maghrib_angle = 4.5; p.maghrib_minutes = 0.0;
    } else if (!strcmp(name, "Jafari")) {
        p.fajr_angle = 16.0; p.maghrib_angle = 4.0; p.maghrib_minutes = 0.0;
    } else if (!strcmp(name, "France")) {
        p.fajr_angle = 12.0; p.isha_angle = 12.0;
    } else if (!strcmp(name, "Russia")) {
        p.fajr_angle = 16.0; p.isha_angle = 15.0;
    } else if (!strcmp(name, "Singapore")) {
        p.fajr_angle = 20.0; p.isha_angle = 18.0;
    } else {
        return 0;
    }

    *out = p;
    return 1;
}
