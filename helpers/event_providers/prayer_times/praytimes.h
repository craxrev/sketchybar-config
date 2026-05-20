/*
 * praytimes.h — Islamic prayer time calculator
 *
 * C port of PrayTimes.js v3.2 by Hamid Zarrabi-Zadeh (MIT, praytimes.org).
 * Math is identical to the JS source; only the language differs.
 */

#ifndef PRAYTIMES_H
#define PRAYTIMES_H

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    PT_FAJR = 0,
    PT_SUNRISE,
    PT_DHUHR,
    PT_ASR,
    PT_SUNSET,
    PT_MAGHRIB,
    PT_ISHA,
    PT_MIDNIGHT,
    PT_COUNT
} PtPrayer;

typedef enum {
    PT_ASR_STANDARD = 1, /* shadow factor 1 (Shafi/Maliki/Hanbali) */
    PT_ASR_HANAFI   = 2  /* shadow factor 2 */
} PtAsr;

typedef enum {
    PT_HL_NONE,
    PT_HL_NIGHT_MIDDLE,
    PT_HL_ONE_SEVENTH,
    PT_HL_ANGLE_BASED
} PtHighLats;

typedef struct {
    /* Either fajr_angle (deg below horizon) — always angle-based. */
    double fajr_angle;

    /* Maghrib: angle or fixed minutes after sunset. If maghrib_minutes > 0 it
       takes precedence. */
    double maghrib_angle;
    double maghrib_minutes;

    /* Isha: angle or fixed minutes after maghrib. If isha_minutes > 0 it takes
       precedence. */
    double isha_angle;
    double isha_minutes;

    /* Built-in Dhuhr offset in minutes (PrayTimes.js `dhuhr` param). */
    double dhuhr_offset;

    PtAsr      asr;
    PtHighLats high_lats;

    /* Additional per-prayer offsets in minutes, applied after the base
       calculation (PrayTimes.js `tune`). */
    double tune[PT_COUNT];
} PtParams;

typedef struct {
    /* UTC hours since UTC midnight of (year, month, day). May be <0 or >24
       at extreme longitudes. */
    double hours[PT_COUNT];
} PtTimes;

/* Compute prayer times.
 *
 * `lat`, `lng` are decimal degrees. `year`/`month`/`day` are the target date
 * (interpreted as UTC date by the underlying algorithm — pass the local date
 * for typical use; results are bounded by the local day at most longitudes).
 */
void pt_compute(double lat, double lng,
                int year, int month, int day,
                const PtParams* params,
                PtTimes* out);

/* Fill `out` with the named upstream PrayTimes.js method preset.
 *
 * Recognised names: MuslimWorldLeague (alias MWL), ISNA (alias NorthAmerica),
 * Egyptian (alias Egypt), UmmAlQura (alias Makkah), Karachi, Tehran, Jafari,
 * France, Russia, Singapore.
 *
 * Returns 1 on match, 0 if `name` is unknown.
 */
int pt_get_method(const char* name, PtParams* out);

#ifdef __cplusplus
}
#endif

#endif
