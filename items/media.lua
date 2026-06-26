local icons = require("icons")
local colors = require("colors")
local settings = require("settings")
local icon_for_app = require("helpers.icon_for_app")

-- The leading pill icon shows the source app (Deezer/Spotify/browser/...) using the
-- same icon mechanism as items/spaces.lua: helpers.icon_for_app + the sketchybar-app-font.
local APP_FONT = "sketchybar-app-font:Regular:16.0"

-- macOS Sequoia locked down the MediaRemote framework, so sketchybar's
-- "media_change" event never fires. Instead we poll nowplaying-cli, which
-- reflects whatever owns the system now-playing (any music app, browser, etc.).
local artwork_path = "/tmp/sketchybar_media_artwork.jpg"

-- Stacked text column width. Chosen so the whole widget is a fixed 145px
-- (icon + 5/5 insets add ~35px overhead). The artist row is pulled back onto the
-- title row with negative padding so the two render as two stacked lines.
local COL_W = 113
local TITLE_SIZE = 11.0  -- title row font size (shared by the label and textfit measuring)
local ARTIST_SIZE = 9.0  -- artist row font size (shared by the label and textfit measuring)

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

-- App-icon item (leftmost in the pill) and the polling anchor.
local media_item = sbar.add("item", "media", {
    position = "right",
    drawing = false,
    update_freq = 2,
    updates = true, -- keep polling even while hidden so we notice playback starting
    icon = {
        string = "",
        font = APP_FONT,
        padding_right = 2, -- + title's -5 padding_left = tighter icon->text gap
    },
    label = { drawing = false },
})

local media_bracket = sbar.add("bracket", "media.bracket", {
    media_item.name, media_title.name, media_artist.name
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

-- The popup play/pause button reflects the real playback state from polling (so
-- external pause/play shows too), but only writes when the glyph actually changes,
-- avoiding flicker. A manual toggle flips it instantly and suppresses the next poll
-- so nowplaying-cli's lagging playbackRate can't briefly flip it back.
local is_playing = false
local current_glyph = nil
local suppress_icon = 0

local function set_state(playing)
    is_playing = playing
    local glyph = playing and icons.media.pause or icons.media.play
    if glyph ~= current_glyph then
        current_glyph = glyph
        pop_play:set({ icon = { string = glyph } })
    end
end

-- Shell single-quote a value so titles/artists/bundle ids containing spaces or
-- quotes can't break out of or inject into the commands we build.
local function shq(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

-- nowplaying-cli get-raw is JSON, so string values arrive with escaped quotes
-- (\") and backslashes; undo those so a title like Say "Yes" renders correctly.
local function unescape(s) return s and (s:gsub("\\(.)", "%1")) or s end

-- Resolve the now-playing source's bundle id to an app-font glyph (cached per app).
-- nowplaying-cli only gives a bundle id, but app_icons is keyed on the app's
-- display name (localizedName), by sketchybar-app-font convention. macOS derives
-- that name as CFBundleDisplayName -> CFBundleName -> filename, so read the bundle's
-- Info.plist in that order to land on the table's key (e.g. the on-disk
-- "Visual Studio Code.app" resolves to "Code", not its filename).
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

local last_title = nil
local last_artist = nil
local art_done = false
local function update()
    sbar.exec(
        "nowplaying-cli get-raw 2>/dev/null | grep -E '(InfoArtist|InfoTitle|PlaybackRate|ClientBundleIdentifier)\"'",
        function(raw)
            -- Capture greedily to the LAST quote on the line (not the first), so
            -- escaped inner quotes in a JSON string value aren't mistaken for the
            -- closing quote; then unescape. [^\r\n] keeps it within the field's line.
            local title = unescape(raw:match('InfoTitle"%s*:%s*"([^\r\n]*)"'))
            local artist = unescape(raw:match('InfoArtist"%s*:%s*"([^\r\n]*)"'))
            local rate = raw:match('PlaybackRate"%s*:%s*([%-%d%.]+)')
            local bundle = raw:match('ClientBundleIdentifier"%s*:%s*"([^\r\n]*)"')

            local active = title ~= nil and title ~= ""
            if not active then
                media_item:set({ drawing = false })
                media_title:set({ drawing = false })
                media_artist:set({ drawing = false })
                media_bracket:set({ drawing = false, popup = { drawing = false } })
                media_padding:set({ drawing = false })
                last_title = nil
                last_artist = nil
                return
            end

            artist = artist or ""

            media_item:set({ drawing = true })
            media_bracket:set({ drawing = true })
            media_padding:set({ drawing = true })
            set_app_icon(bundle)

            -- Set label text only when it changes; re-setting it every poll would
            -- restart the scrolling-text animation.
            if title ~= last_title then
                last_title = title
                art_done = false
                media_title:set({ drawing = true, label = title })
                fit_max_chars(media_title, TITLE_SIZE, title, function() return last_title end)
                pop_cover:set({ drawing = false }) -- hide previous cover until this track's art resolves
            end
            if artist ~= last_artist then
                last_artist = artist
                art_done = false -- re-fetch art on artist change too (same-titled tracks)
                local has_artist = artist ~= ""
                media_artist:set({ drawing = has_artist, label = artist })
                -- Center a lone title; raise it to the top of the stack when paired.
                media_title:set({ label = { y_offset = has_artist and 5 or 0 } })
                fit_max_chars(media_artist, ARTIST_SIZE, artist, function() return last_artist end)
                pop_cover:set({ drawing = false })
            end

            -- Reflect real playback state, unless we're briefly suppressing after a click.
            local playing = rate ~= nil and (tonumber(rate) or 0) > 0
            if suppress_icon > 0 then
                suppress_icon = suppress_icon - 1
            else
                set_state(playing)
            end

            -- macOS populates artwork lazily (browser videos can take tens of seconds),
            -- so keep checking every poll until it appears. This is cheap while absent:
            -- `get artworkData` returns "null" instantly; the decode only runs once art
            -- actually exists. Art-less sources simply stay controls-only forever.
            if not art_done then
                sbar.exec(
                    "d=$(nowplaying-cli get artworkData 2>/dev/null); "
                    .. "if [ -n \"$d\" ] && [ \"$d\" != null ]; then "
                    .. "printf '%s' \"$d\" | base64 --decode > " .. artwork_path .. " 2>/dev/null && echo ok; fi",
                    function(res)
                        if res and res:match("ok") then
                            art_done = true
                            pop_cover:set({ drawing = true, background = { image = { string = artwork_path } } })
                        end
                    end
                )
            end
        end
    )
end

-- prev/next: run the command, then re-poll shortly to refresh title/artwork.
local function control(cmd)
    sbar.exec("nowplaying-cli " .. cmd)
    sbar.delay(0.5, update)
end

local function toggle_play()
    sbar.exec("nowplaying-cli togglePlayPause")
    set_state(not is_playing) -- instant feedback
    suppress_icon = 1         -- let the lagging playbackRate settle before polling re-asserts
end

media_item:subscribe("routine", update)
media_item:subscribe("forced", update)

-- Whole pill (icon + both text rows) toggles the popup; leaving it hides the popup.
for _, it in ipairs({ media_item, media_title, media_artist }) do
    it:subscribe("mouse.clicked", function()
        media_bracket:set({ popup = { drawing = "toggle" } })
    end)
    it:subscribe("mouse.exited.global", function()
        media_bracket:set({ popup = { drawing = false } })
    end)
end

pop_prev:subscribe("mouse.clicked", function() control("previous") end)
pop_play:subscribe("mouse.clicked", toggle_play)
pop_next:subscribe("mouse.clicked", function() control("next") end)

update()
