local icons = require("icons")
local colors = require("colors")
local settings = require("settings")
local icon_for_app = require("helpers.icon_for_app")

-- DEPENDENCIES (set up per-machine; not in this repo):
--   * `media-control` (brew install media-control) — the mediaremote-adapter
--     wrapper this widget streams now-playing data from. Provides the binary used
--     by helpers/media_stream.sh and for controls/artwork below.
--   * SbarLua (sketchybar.so) must be compiled against the CURRENTLY installed Lua.
--     A Homebrew Lua minor bump (e.g. 5.4 -> 5.5) breaks the old build and segfaults
--     the bar on the next reload; rebuild via FelixKratz/SbarLua `make install`.

-- The leading pill icon shows the source app (Deezer/Spotify/browser/...) using the
-- same icon mechanism as items/spaces.lua: helpers.icon_for_app + the sketchybar-app-font.
local APP_FONT = "sketchybar-app-font:Regular:16.0"

-- macOS 15.4+ locked down the MediaRemote framework, so neither sketchybar's
-- "media_change" event nor a direct framework query works for us. Instead a
-- persistent helper (helpers/media_stream.sh) runs `media-control stream`, which
-- reaches MediaRemote via the /usr/bin/perl trampoline, and forwards each
-- now-playing JSON line to us as a custom `now_playing` event. Because the
-- stream only emits on real changes (play/pause/seek/track), we interpolate the
-- elapsed position locally on a 1s tick for a smooth, fork-free progress bar.
local artwork_path = "/tmp/sketchybar_media_artwork.jpg"

-- Stacked text column width. Chosen so the whole widget is a fixed 145px
-- (icon + 5/5 insets add ~35px overhead). The artist row is pulled back onto the
-- title row with negative padding so the two render as two stacked lines.
local COL_W = 113
local TITLE_SIZE = 11.0  -- title row font size (shared by the label and textfit measuring)
local ARTIST_SIZE = 9.0  -- artist row font size (shared by the label and textfit measuring)

-- Progress "fill": sketchybar has no partial-background property, so we fake it.
-- A leftmost member draws a translucent bar of width = progress * FILL_W_MAX, with
-- padding_right = -(width + inset) so its layout footprint is zero (it doesn't shift
-- the icon or text — it just tints the left portion of the pill on top of them).
-- The fill spans only the text column, skipping the app icon: FILL_LEFT is the
-- offset from the pill's left edge to where the text block starts, FILL_W_MAX is the
-- 100% width (text-left to just inside the right border). calibrate() measures both
-- from the rendered title/bracket geometry. Defaults cover the first frame.
local FILL_LEFT = 30
local FILL_W_MAX = 108
-- Fill tint reflects playback state (blue while playing, muted grey while paused).
local FILL_PLAYING = colors.with_alpha(colors.blue, 0.20)
local FILL_PAUSED = colors.with_alpha(colors.grey, 0.20)

-- Two stacked text rows: title (top) over artist/channel (bottom).
-- Bottom row first (rightmost): width=0 so it overlaps the title's column instead
-- of consuming layout width, and so the bracket sizes to the title row below.
-- Both rows scroll natively (sketchybar's scroll keys off the LABEL, not item width)
-- as long as each row's max_chars keeps its scroll window narrower than COL_W.
local media_artist = sbar.add("item", "media.artist", {
    position = "right",
    drawing = false,
    width = 0,
    padding_left = -5,
    icon = { drawing = false },
    label = {
        string = "",
        width = COL_W,
        align = "left",
        max_chars = 22, -- fills more of the column; still under COL_W so native scroll engages
        y_offset = -7,
        color = colors.with_alpha(colors.white, 0.6),
        font = { size = ARTIST_SIZE },
    },
})

local media_title = sbar.add("item", "media.title", {
    position = "right",
    drawing = false,
    padding_left = -5,
    icon = { drawing = false },
    label = {
        string = "",
        width = COL_W,
        align = "left",
        max_chars = 18, -- ~chars that actually fit COL_W at size 11; longer scrolls (no clip)
        y_offset = 5,
        font = { size = TITLE_SIZE },
    },
})

-- App-icon item (leftmost in the pill). update_freq=1 drives the interpolation tick.
local media_item = sbar.add("item", "media", {
    position = "right",
    drawing = false,
    update_freq = 1,
    updates = true, -- keep ticking even while hidden so we react the instant playback starts
    icon = {
        string = "",
        font = APP_FONT,
        padding_right = 2, -- + title's -5 padding_left = tighter icon->text gap
    },
    label = { drawing = false },
})

-- Added after media_item -> leftmost in layout. width/padding set per tick().
local media_fill = sbar.add("item", "media.fill", {
    position = "right",
    drawing = false,
    width = 0,
    padding_left = 0,
    padding_right = 0,
    icon = { drawing = false },
    label = { drawing = false },
    background = {
        color = colors.with_alpha(colors.blue, 0.20),
        -- Squarer + slightly taller than the inner area so the fill pushes into the
        -- pill's rounded corners instead of leaving empty wedges there. (The pill's
        -- inner radius is ~7; a smaller radius here fills the corners better.)
        corner_radius = 4,
        height = 26,
        border_width = 0,
    },
})

local media_bracket = sbar.add("bracket", "media.bracket", {
    media_item.name, media_title.name, media_artist.name, media_fill.name
}, {
    background = { color = colors.bg1 },
    popup = { align = "center", horizontal = true },
    drawing = false,
})

local media_padding = sbar.add("item", "media.padding", {
    position = "right",
    drawing = false,
    width = settings.group_paddings,
})

-- Popup: album cover + transport controls in a centered row.
local pop_cover = sbar.add("item", "media.cover", {
    position = "popup." .. media_bracket.name,
    drawing = false,
    background = {
        image = { string = artwork_path, scale = 0.5, corner_radius = 9, border_width = 0 },
        color = colors.transparent,
    },
    icon = { drawing = false },
    label = { drawing = false },
})

local pop_prev = sbar.add("item", "media.prev", {
    position = "popup." .. media_bracket.name,
    icon = { string = icons.media.back },
    label = { drawing = false },
})
local pop_play = sbar.add("item", "media.playpause", {
    position = "popup." .. media_bracket.name,
    icon = { string = icons.media.play_pause },
    label = { drawing = false },
})
local pop_next = sbar.add("item", "media.next", {
    position = "popup." .. media_bracket.name,
    icon = { string = icons.media.forward },
    label = { drawing = false },
})

-- Shell single-quote a value so titles/artists/bundle ids containing spaces or
-- quotes can't break out of or inject into the commands we build.
local function shq(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

-- The popup play/pause button reflects real playback state (so external pause/play
-- shows too), writing only when the glyph actually changes to avoid flicker.
local is_playing = false
local current_glyph = nil
local current_fill_col = nil
local function set_state(playing)
    is_playing = playing
    local glyph = playing and icons.media.pause or icons.media.play
    if glyph ~= current_glyph then
        current_glyph = glyph
        pop_play:set({ icon = { string = glyph } })
    end
    local col = playing and FILL_PLAYING or FILL_PAUSED
    if col ~= current_fill_col then
        current_fill_col = col
        media_fill:set({ background = { color = col } })
    end
end

-- Resolve the now-playing source's bundle id to an app-font glyph (cached per app).
-- media-control gives a bundle id, but app_icons is keyed on the app's display name
-- (localizedName), by sketchybar-app-font convention. macOS derives that name as
-- CFBundleDisplayName -> CFBundleName -> filename, so read the bundle's Info.plist
-- in that order to land on the table's key (e.g. the on-disk "Visual Studio
-- Code.app" resolves to "Code", not its filename).
local last_bundle = nil
local function set_app_icon(bundle)
    if bundle == last_bundle then return end
    last_bundle = bundle
    if not bundle or bundle == "" then return end
    local query = shq("kMDItemCFBundleIdentifier == '" .. bundle .. "'")
    local cmd = 'p=$(mdfind ' .. query .. ' 2>/dev/null | head -1); [ -z "$p" ] && exit; '
        .. 'n=$(defaults read "$p/Contents/Info" CFBundleDisplayName 2>/dev/null); '
        .. '[ -z "$n" ] && n=$(defaults read "$p/Contents/Info" CFBundleName 2>/dev/null); '
        .. '[ -z "$n" ] && n=$(basename "$p" .app); printf %s "$n"'
    sbar.exec(cmd, function(name)
        if bundle ~= last_bundle then return end -- stale: source changed since request
        name = name and name:match("^%s*(.-)%s*$") -- trim stray whitespace
        media_item:set({ icon = { string = icon_for_app(name) } })
    end)
end

-- Per-track text fitting: SF Pro is proportional, so a fixed max_chars clips the
-- two rows at different pixel positions. The textfit helper measures each string
-- and returns how many leading chars fit TARGET_PX, so we set each row's max_chars
-- to land its scroll/clip window on the same column edge.
local TEXTFIT = "$CONFIG_DIR/helpers/textfit/bin/textfit"
local TARGET_PX = COL_W - 6 -- column minus the label's 3+3 padding
local FONT_FAMILY = settings.font.text
local FONT_STYLE = settings.font.style_map["Semibold"]

-- `current` returns the live text for this row; the helper is async, so we drop
-- the result if the track changed meanwhile (otherwise a stale, out-of-order
-- callback can clobber max_chars with a value computed for the previous title).
local function fit_max_chars(item, size, text, current)
    if text == nil or text == "" then return end
    local cmd = TEXTFIT .. " " .. shq(FONT_FAMILY) .. " " .. shq(FONT_STYLE)
        .. " " .. size .. " " .. TARGET_PX .. " " .. shq(text)
    sbar.exec(cmd, function(out)
        if current() ~= text then return end -- stale: row changed since request
        local n = tonumber((out or ""):match("%d+"))
        if n and n > 0 then
            -- Bounce through 0 first: sketchybar only recomputes the clip width when
            -- the string is longer than max_chars, so raising it for a now-fitting
            -- title would otherwise leave the width stuck at the previous value.
            item:set({ label = { max_chars = 0 } })
            item:set({ label = { max_chars = n } })
        end
    end)
end

-- ── Now-playing state, fed by the now_playing stream ─────────────────────────
local active = false
local last_title, last_artist = nil, nil
local art_done = false
-- Interpolation baseline: the last reported elapsed, when we received it, and the
-- rate — so tick() can extrapolate the live position between stream events.
local base_elapsed, base_at, rate, dur = nil, 0, 0, 0
local playing = false
local last_fw = -1

local function hide_all()
    active = false
    media_item:set({ drawing = false })
    media_title:set({ drawing = false })
    media_artist:set({ drawing = false })
    media_bracket:set({ drawing = false, popup = { drawing = false } })
    media_padding:set({ drawing = false })
    media_fill:set({ drawing = false })
    last_title, last_artist, base_elapsed, last_fw = nil, nil, nil, -1
end

-- Album art: media-control's `get` carries artworkData (base64). Browsers populate
-- it lazily (videos can take seconds), so retry a few times on a track change.
-- `token` pins the request to the current track; if it changes we drop the result.
local function track_token() return (last_title or "") .. "\0" .. (last_artist or "") end
local function fetch_art(tries, token)
    if art_done or token ~= track_token() then return end
    -- media-control's artworkData is base64 with JSON-escaped slashes (\/); strip the
    -- backslashes (tr -d '\\') before decoding or base64 chokes and writes nothing.
    sbar.exec(
        "d=$(media-control get 2>/dev/null | grep -oE '\"artworkData\":\"[^\"]*\"' | sed 's/.*:\"//;s/\"$//' | tr -d '\\\\'); "
        .. "[ -n \"$d\" ] && printf '%s' \"$d\" | base64 --decode > " .. artwork_path .. " 2>/dev/null && echo ok",
        function(res)
            if token ~= track_token() then return end -- stale: track changed
            if res and res:match("ok") then
                art_done = true
                pop_cover:set({ drawing = true, background = { image = { string = artwork_path } } })
            elseif tries > 0 then
                sbar.delay(2, function() fetch_art(tries - 1, token) end)
            end
        end
    )
end

-- Recompute the fill width from the interpolated position. Cheap, pure Lua; runs
-- every second (routine) and immediately on each stream event.
local function tick()
    if not active or not base_elapsed or dur <= 0 then return end
    local pos = base_elapsed
    if playing and rate > 0 then pos = pos + (os.time() - base_at) * rate end
    if pos < 0 then pos = 0 elseif pos > dur then pos = dur end
    local fw = math.floor(FILL_W_MAX * (pos / dur))
    if fw ~= last_fw then
        last_fw = fw
        -- padding_left offsets the fill to the text column (past the icon);
        -- padding_right cancels both so the fill adds no layout width
        -- (footprint = FILL_LEFT + fw - (fw + FILL_LEFT) = 0).
        media_fill:set({
            drawing = fw > 0, width = fw,
            padding_left = FILL_LEFT, padding_right = -(fw + FILL_LEFT),
        })
    end
end

-- Self-calibrate the fill's full width to the actually-rendered pill, so a 100%
-- track fills edge-to-edge regardless of the app-icon glyph width (no magic
-- number). Queried once the pill is drawn; keeps the default if parsing fails.
local calibrated = false
local function calibrate()
    -- sbar.exec auto-parses the query JSON into a table. The fill starts at the text
    -- column's left edge (title origin, so it skips the icon) and ends just inside the
    -- pill's right border (bracket right - background padding - border).
    local function rect_of(t)
        if type(t) ~= "table" or type(t.bounding_rects) ~= "table" then return nil end
        for _, r in pairs(t.bounding_rects) do
            if type(r) == "table" and type(r.size) == "table" and type(r.origin) == "table" then
                return tonumber(r.origin[1]) or tonumber(r.origin["1"]),
                    tonumber(r.size[1]) or tonumber(r.size["1"])
            end
        end
    end
    sbar.exec("sketchybar --query media.bracket", function(b)
        sbar.exec("sketchybar --query media.title", function(t)
            if type(b) ~= "table" then return end
            local bx, bw = rect_of(b)
            local tx = rect_of(t)
            local bg = b.geometry and b.geometry.background
            local edge = (bg and tonumber(bg.padding_left) or 5) + (bg and tonumber(bg.border_width) or 2)
            if bx and bw and tx then
                FILL_LEFT = math.floor(tx - bx)               -- start under the text block
                FILL_W_MAX = math.floor(bx + bw - edge - tx)  -- to just inside the right border
            end
            last_fw = -1
            tick()
        end)
    end)
end

-- A now-playing JSON line arrived (full payload — stream runs with --no-diff).
-- SbarLua parses JSON-valued trigger variables into Lua tables, so env.INFO is
-- already { type=, diff=, payload={...} } — no manual JSON parsing needed.
local function on_event(env)
    local info = env and env.INFO
    local p = (type(info) == "table") and info.payload or nil
    local title = p and p.title
    if not title or title == "" then hide_all(); return end

    active = true
    local artist = p.artist or ""
    local bundle = p.bundleIdentifier
    dur = tonumber(p.duration) or 0
    rate = tonumber(p.playbackRate) or 0
    playing = p.playing == true
    base_elapsed = tonumber(p.elapsedTime) or 0
    base_at = os.time()

    local bundle_changed = bundle ~= last_bundle
    media_item:set({ drawing = true })
    media_bracket:set({ drawing = true })
    media_padding:set({ drawing = true })
    set_app_icon(bundle)

    -- (Re)measure the pill once it's drawn / whenever the app (icon width) changes.
    if not calibrated or bundle_changed then
        calibrated = true
        sbar.delay(0.4, calibrate)
    end

    local title_changed = title ~= last_title
    local artist_changed = artist ~= last_artist
    -- Set label text only when it changes; re-setting it restarts the scroll animation.
    if title_changed then
        last_title = title
        media_title:set({ drawing = true, label = title })
        fit_max_chars(media_title, TITLE_SIZE, title, function() return last_title end)
    end
    if artist_changed then
        last_artist = artist
        local has_artist = artist ~= ""
        media_artist:set({ drawing = has_artist, label = artist })
        -- Center a lone title; raise it to the top of the stack when paired.
        media_title:set({ label = { y_offset = has_artist and 5 or 0 } })
        fit_max_chars(media_artist, ARTIST_SIZE, artist, function() return last_artist end)
    end
    if title_changed or artist_changed then
        art_done = false
        pop_cover:set({ drawing = false }) -- hide previous cover until this track's art resolves
        fetch_art(3, track_token())
    end

    set_state(playing)

    if dur <= 0 then -- live stream / radio: no meaningful progress
        media_fill:set({ drawing = false }); last_fw = -1
    else
        last_fw = -1 -- force a redraw against the new baseline
        tick()
    end
end

-- Controls go straight to media-control; the stream pushes the resulting state
-- back as a now_playing event, so no manual re-poll is needed.
local function control(cmd) sbar.exec("media-control " .. cmd) end
local function toggle_play()
    sbar.exec("media-control toggle-play-pause")
    set_state(not is_playing) -- instant feedback; the stream event re-affirms it
end

-- Custom event name (NOT "media_change" — that's a built-in sketchybar event and
-- collides, swallowing our INFO payload). The launcher triggers this name.
sbar.add("event", "now_playing")
media_item:subscribe("now_playing", on_event)
media_item:subscribe("routine", tick)
media_item:subscribe("forced", tick)

-- Whole pill toggles the popup; leaving it hides the popup. media_fill is included
-- because it draws on top of the text and would otherwise swallow clicks over the
-- filled portion (making the pill feel unclickable once the bar has grown).
for _, it in ipairs({ media_item, media_title, media_artist, media_fill }) do
    it:subscribe("mouse.clicked", function()
        media_bracket:set({ popup = { drawing = "toggle" } })
    end)
    it:subscribe("mouse.exited.global", function()
        media_bracket:set({ popup = { drawing = false } })
    end)
end

pop_prev:subscribe("mouse.clicked", function() control("previous-track") end)
pop_play:subscribe("mouse.clicked", toggle_play)
pop_next:subscribe("mouse.clicked", function() control("next-track") end)

-- Launch the persistent now-playing stream (detached so it survives reloads; the
-- script's own mkdir lock prevents duplicate instances).
sbar.exec("nohup $CONFIG_DIR/helpers/media_stream.sh >/dev/null 2>&1 &")
