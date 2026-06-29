#!/usr/bin/env bash
# prayer_sound.sh — playback control for the prayer widget.
#   alarm-start / alarm-stop : looping pre-adhan alarm (system Ping)
#   adhan <file> / adhan-stop : one-shot adhan from helpers/sounds/<file>
# afplay has no loop/stop control, so background processes are tracked via pidfiles.

SOUNDS="$(cd "$(dirname "$0")" && pwd)"
ALARM_PID="/tmp/sketchybar_prayer_alarm.pid"
ADHAN_PID="/tmp/sketchybar_prayer_adhan.pid"
PING="/System/Library/Sounds/Ping.aiff"

stop_pid() {
    [ -f "$1" ] || return
    local p; p="$(cat "$1")"
    pkill -P "$p" 2>/dev/null   # kill child afplay of a loop subshell
    kill "$p" 2>/dev/null
    rm -f "$1"
}

case "$1" in
    alarm-start)
        [ -f "$ALARM_PID" ] && kill -0 "$(cat "$ALARM_PID" 2>/dev/null)" 2>/dev/null && exit 0
        ( while :; do afplay -t 0.5 "$PING"; done ) & echo $! > "$ALARM_PID" ;;
    alarm-stop)
        stop_pid "$ALARM_PID"
        pkill -f "afplay -t 0.5 $PING" 2>/dev/null ;;   # catch an orphan spawned mid-kill
    adhan)
        stop_pid "$ADHAN_PID"
        ( afplay "$SOUNDS/$2" ) & echo $! > "$ADHAN_PID" ;;
    adhan-stop)
        stop_pid "$ADHAN_PID" ;;
esac
