#!/usr/bin/env bash
# prayer_sound.sh — playback control for the prayer widget.
#   alarm-start / alarm-stop : pre-adhan alarm (one continuous afplay of alarm.mp3,
#                              a pre-baked Ping-every-0.5s tone -> rock-steady cadence,
#                              no per-ping respawn jitter; file outlasts the 10m window)
#   adhan <file> / adhan-stop : one-shot adhan from helpers/sounds/<file>
# afplay has no stop control, so each player is a single tracked process (pidfile).

SOUNDS="$(cd "$(dirname "$0")" && pwd)"
ALARM_PID="/tmp/sketchybar_prayer_alarm.pid"
ADHAN_PID="/tmp/sketchybar_prayer_adhan.pid"
DAEMON_PID="/tmp/sketchybar_prayer_daemon.pid"
ALARM_FILE="$SOUNDS/alarm.mp3"

stop_pid() {
    [ -f "$1" ] || return
    local p; p="$(cat "$1")"
    kill "$p" 2>/dev/null
    rm -f "$1"
}

stop_alarm() { stop_pid "$ALARM_PID"; pkill -f "afplay $ALARM_FILE" 2>/dev/null; }

case "$1" in
    alarm-start)
        [ -f "$ALARM_PID" ] && kill -0 "$(cat "$ALARM_PID" 2>/dev/null)" 2>/dev/null && exit 0
        afplay "$ALARM_FILE" & echo $! > "$ALARM_PID" ;;
    alarm-stop)
        stop_alarm ;;
    adhan)
        stop_pid "$ADHAN_PID"
        afplay "$SOUNDS/$2" & echo $! > "$ADHAN_PID" ;;
    adhan-stop)
        stop_pid "$ADHAN_PID" ;;
    silence)
        # stop whatever is currently playing (alarm and/or adhan).
        # The daemon's alarm latch won't restart a manually-silenced alarm this window.
        stop_alarm
        stop_pid "$ADHAN_PID" ;;
    daemon-start)
        pkill -f adhan_daemon.sh 2>/dev/null   # kill ANY prior instance (TERM-trap stops its alarm)
        stop_pid "$DAEMON_PID"
        stop_alarm
        "$SOUNDS/adhan_daemon.sh" & echo $! > "$DAEMON_PID" ;;
    daemon-stop)
        pkill -f adhan_daemon.sh 2>/dev/null
        stop_pid "$DAEMON_PID"
        stop_alarm ;;
esac
