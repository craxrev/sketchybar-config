#!/usr/bin/env bash
# Persistent now-playing event source for the media widget.
#
# `media-control` (the mediaremote-adapter Homebrew wrapper) streams now-playing
# JSON by driving the MediaRemote framework through /usr/bin/perl, whose code
# signature (com.apple.perl) is what lets it past the macOS 15.4+ MediaRemote
# lockdown that returns NULL to ordinary processes. Each JSON line is forwarded
# to sketchybar as a `now_playing` event; items/media.lua parses it.
#
# We respawn the stream if it exits (source app quit, transient error). A
# single-instance lock (atomic mkdir, below) keeps one instance across
# `sketchybar --reload` — the already-running launcher holds the lock and keeps
# going, and the freshly-spawned one exits immediately.

export PATH="/opt/homebrew/bin:/usr/bin:/bin:$PATH"

# Single-instance lock (atomic mkdir). Across `sketchybar --reload` the existing
# launcher holds the lock and keeps running; the freshly-spawned one exits. A
# stale lock left by a crash is reclaimed once its recorded pid is gone.
LOCK="/tmp/sketchybar_media_stream.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
    if kill -0 "$(cat "$LOCK/pid" 2>/dev/null)" 2>/dev/null; then exit 0; fi
    rm -rf "$LOCK"; mkdir "$LOCK" 2>/dev/null || exit 0
fi
echo "$$" > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

while true; do
    media-control stream --no-artwork --no-diff 2>/dev/null | while IFS= read -r line; do
        sketchybar --trigger now_playing INFO="$line"
    done
    # Stream ended (no source / error). Back off briefly, then reconnect.
    sleep 1
done
