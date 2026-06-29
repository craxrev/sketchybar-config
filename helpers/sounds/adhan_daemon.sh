#!/usr/bin/env bash
# adhan_daemon.sh — schedules the pre-adhan alarm and the adhan itself,
# independent of sketchybar's render loop. The bar's per-second tick freezes
# when a fullscreen app occludes the menu bar (App Nap / hidden-bar throttling),
# which previously delayed the alarm and skipped the adhan entirely. This daemon
# runs as a plain background process, so it fires regardless of fullscreen.
#
# Loop: read prayer times -> keep the looping alarm on during the 10 min before
# each of the 5 prayers -> play the adhan at the prayer time. Sleeps are capped
# at 60s so it recovers cleanly from system sleep, day rollover, and drift; a
# prayer the Mac slept through is already in the past, so it's skipped (matching
# the "asleep at 0s -> no adhan" rule).

HERE="$(cd "$(dirname "$0")" && pwd)"
HELPER="${PRAYER_HELPER:-$HERE/../event_providers/prayer_times/bin/prayer_times}"
SND="$HERE/prayer_sound.sh"

# adhan-bearing prayers (Sunrise / yesterday's Isha excluded) -> sound file
PRAYERS="T_FAJR:adhan_fajr.mp3 T_DHUHR:adhan.mp3 T_ASR:adhan.mp3 T_MAGHRIB:adhan.mp3 T_ISHA:adhan.mp3 TM_FAJR:adhan_fajr.mp3"

alarm_state=0
last_fired=0

start_alarm() { [ "$alarm_state" -eq 1 ] || { "$SND" alarm-start; alarm_state=1; }; }
stop_alarm()  { [ "$alarm_state" -eq 0 ] || { "$SND" alarm-stop;  alarm_state=0; }; }

# Interruptible sleep: bash defers a trap until a foreground `sleep` returns, so
# `sleep & wait` lets TERM tear the daemon down promptly (no lingering instance
# overlapping a fresh one on reload).
SLEEP_PID=
naptime() { sleep "$1" & SLEEP_PID=$!; wait "$SLEEP_PID" 2>/dev/null; SLEEP_PID=; }
trap 'stop_alarm; [ -n "$SLEEP_PID" ] && kill "$SLEEP_PID" 2>/dev/null; exit 0' TERM INT

while :; do
    eval "$("$HELPER" 2>/dev/null)"
    now=$(date +%s)

    next=0; file=""
    for kv in $PRAYERS; do
        k=${kv%%:*}; f=${kv##*:}; t=${!k}
        [ -n "$t" ] || continue
        if [ "$t" -gt "$now" ] && { [ "$next" -eq 0 ] || [ "$t" -lt "$next" ]; }; then
            next=$t; file=$f
        fi
    done

    if [ "$next" -eq 0 ]; then stop_alarm; naptime 60; continue; fi

    delta=$((next - now))
    if [ "$delta" -le 600 ]; then start_alarm; else stop_alarm; fi

    # Sleep to the -10m boundary (if still outside it), else to the prayer time,
    # capped at 60s so a system-sleep/drift can't make us overshoot blindly.
    if [ "$delta" -gt 600 ]; then s=$((delta - 600)); else s=$delta; fi
    [ "$s" -gt 60 ] && s=60
    [ "$s" -lt 1 ] && s=1
    naptime "$s"

    now=$(date +%s)
    if [ "$now" -ge "$next" ]; then
        stop_alarm
        # fire only if we woke within ~90s of the time (skip long-sleep overshoot)
        if [ "$next" != "$last_fired" ] && [ "$now" -lt $((next + 90)) ]; then
            "$SND" adhan "$file"
        fi
        last_fired=$next
        naptime 3
    fi
done
