local icons = require("icons")
local colors = require("colors")
local settings = require("settings")

local helper = "$CONFIG_DIR/helpers/event_providers/prayer_times/bin/prayer_times"
local sound = "$CONFIG_DIR/helpers/sounds/prayer_sound.sh"

local cache = nil
local flash_on = false
local flash_override = nil  -- nil = auto, true = force on, false = force off
local last_natural_zone = false

local adhan_keys = {
    T_FAJR    = "adhan_fajr.mp3", TM_FAJR = "adhan_fajr.mp3",
    T_DHUHR   = "adhan.mp3",      T_ASR   = "adhan.mp3",
    T_MAGHRIB = "adhan.mp3",      T_ISHA  = "adhan.mp3",
    -- T_SUNRISE / Y_ISHA deliberately excluded (no adhan)
}
local fired = {}            -- epoch -> true, so each adhan fires exactly once
local alarm_playing = false

local prayer_order = {
    { name = "Isha",    key = "Y_ISHA" },
    { name = "Fajr",    key = "T_FAJR" },
    { name = "Sunrise", key = "T_SUNRISE" },
    { name = "Dhuhr",   key = "T_DHUHR" },
    { name = "Asr",     key = "T_ASR" },
    { name = "Maghrib", key = "T_MAGHRIB" },
    { name = "Isha",    key = "T_ISHA" },
    { name = "Fajr",    key = "TM_FAJR" },
}

local today_keys = { "T_FAJR", "T_SUNRISE", "T_DHUHR", "T_ASR", "T_MAGHRIB", "T_ISHA" }
local today_names = { "Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha" }

local popup_width = 220

local prayer_bottom = sbar.add("item", "widgets.prayer.bottom", {
    position = "right",
    padding_left = -5,
    width = 0,
    update_freq = 1,
    icon = { drawing = false },
    label = {
        string = "—",
        font = {
            family = settings.font.numbers,
            style = settings.font.style_map["Bold"],
            size = 9.0,
        },
        align = "right",
        y_offset = -4,
    },
})

local prayer_top = sbar.add("item", "widgets.prayer.top", {
    position = "right",
    padding_left = -5,
    icon = { drawing = false },
    label = {
        string = "—",
        font = {
            family = settings.font.text,
            style = settings.font.style_map["Bold"],
            size = 9.0,
        },
        align = "right",
        y_offset = 4,
    },
})

local prayer_icon = sbar.add("item", "widgets.prayer.icon", {
    position = "right",
    padding_right = 8,
    icon = {
        string = icons.prayer,
    },
    label = { drawing = false },
})

local prayer_bracket = sbar.add("bracket", "widgets.prayer.bracket", {
    prayer_icon.name, prayer_top.name, prayer_bottom.name,
}, {
    background = { color = colors.bg1 },
    popup = { align = "center" },
})

sbar.add("item", "widgets.prayer.padding", {
    position = "right",
    width = settings.group_paddings,
})

local popup_rows = {}
for _, p in ipairs(today_names) do
    local row = sbar.add("item", "widgets.prayer.popup." .. p:lower(), {
        position = "popup." .. prayer_bracket.name,
        icon = {
            string = p,
            align = "left",
            width = popup_width / 2,
        },
        label = {
            string = "--:--",
            align = "right",
            width = popup_width / 2,
            font = { family = settings.font.numbers },
        },
    })
    popup_rows[p] = row
end

local function fmt_hm(epoch)
    return os.date("%H:%M", epoch)
end

local function fmt_diff(secs)
    secs = math.abs(secs)
    return string.format("%02d:%02d:%02d",
        math.floor(secs / 3600),
        math.floor((secs % 3600) / 60),
        secs % 60)
end

local function refresh()
    sbar.exec(helper, function(result)
        local c = {}
        for k, v in result:gmatch("([%w_]+)=(%d+)") do
            c[k] = tonumber(v)
        end
        if not c.T_FAJR then return end
        cache = c
        for i, p in ipairs(today_names) do
            popup_rows[p]:set({ label = { string = fmt_hm(c[today_keys[i]]) } })
        end
    end)
end

local function tick()
    if not cache then return end
    local now = os.time()

    if now > cache.TM_FAJR - 3600 then
        refresh()
    end

    local just_fired = false
    for key, file in pairs(adhan_keys) do
        local t = cache[key]
        if t and now >= t and now < t + 2 and not fired[t] then
            fired[t] = true
            just_fired = true
            sbar.exec(sound .. " adhan " .. file)
        end
    end

    local prev_idx, next_idx
    for i, p in ipairs(prayer_order) do
        local t = cache[p.key]
        if not t then break end
        if t <= now then
            prev_idx = i
        else
            next_idx = i
            break
        end
    end
    if not prev_idx or not next_idx then return end

    local prev = prayer_order[prev_idx]
    local nxt = prayer_order[next_idx]
    local diff_prev = now - cache[prev.key]
    local diff_nxt = cache[nxt.key] - now

    local pick, diff, sign
    if diff_prev < diff_nxt then
        pick, diff, sign = prev, diff_prev, "+"
    else
        pick, diff, sign = nxt, diff_nxt, "-"
    end

    local natural_zone = diff <= 600
    if natural_zone ~= last_natural_zone then
        flash_override = nil
        last_natural_zone = natural_zone
    end
    local in_flash_zone
    if flash_override == nil then
        in_flash_zone = natural_zone
    else
        in_flash_zone = flash_override
    end

    local bottom_color = colors.white
    if diff <= 1800 then
        bottom_color = (sign == "+") and colors.blue or colors.red
    end
    local top_color    = colors.white
    local bg_color     = colors.bg1
    local border_color = colors.bg2
    local icon_color   = colors.white
    if in_flash_zone then
        local flash_color = (sign == "+") and colors.blue or colors.red
        local on_fg       = (sign == "+") and colors.black or colors.white
        flash_on = not flash_on
        if flash_on then
            bg_color     = flash_color
            border_color = flash_color
            icon_color   = on_fg
            bottom_color = on_fg
            top_color    = on_fg
        else
            icon_color   = flash_color
            bottom_color = flash_color
        end
    else
        flash_on = false
    end

    local apply = function()
        prayer_top:set({ label = { string = pick.name .. " " .. fmt_hm(cache[pick.key]), color = top_color } })
        prayer_bottom:set({ label = { string = sign .. fmt_diff(diff), color = bottom_color } })
        prayer_icon:set({ icon = { color = icon_color } })
        prayer_bracket:set({ background = { color = bg_color, border_color = border_color } })
    end

    if in_flash_zone then
        sbar.animate("tanh", 10, apply)
    else
        apply()
    end

    local active_name = (sign == "+") and prev.name or nxt.name
    local active_key = (sign == "+") and prev.key or nxt.key
    local is_today = active_key:sub(1, 2) == "T_"
    for _, p in ipairs(today_names) do
        local highlight = is_today and p == active_name
        popup_rows[p]:set({
            icon = { color = highlight and colors.yellow or colors.white },
            label = { color = highlight and colors.yellow or colors.white },
        })
    end

    -- Pre-adhan alarm: loop while flashing toward one of the 5 prayers (not Sunrise),
    -- stopping the instant the adhan fires. cmd+click force-on also plays it as a test.
    local alarm_active = in_flash_zone
        and (flash_override == true or (sign == "-" and nxt.key ~= "T_SUNRISE"))
        and not just_fired
    if alarm_active and not alarm_playing then
        sbar.exec(sound .. " alarm-start"); alarm_playing = true
    elseif not alarm_active and alarm_playing then
        sbar.exec(sound .. " alarm-stop"); alarm_playing = false
    end
end

prayer_bottom:subscribe("routine", tick)
prayer_bottom:subscribe("forced", tick)

local function hide_popup()
    prayer_bracket:set({ popup = { drawing = false } })
end

local function toggle_popup()
    local drawing = prayer_bracket:query().popup.drawing == "off"
    prayer_bracket:set({ popup = { drawing = drawing } })
end

local function on_click(env)
    local mod = env and env.MODIFIER
    if mod == "cmd" then
        local effective
        if flash_override == nil then
            effective = last_natural_zone
        else
            effective = flash_override
        end
        flash_override = not effective
        tick()
    elseif mod == "alt" then
        sbar.exec(sound .. " adhan-stop")   -- silence a playing adhan (irreversible)
    else
        toggle_popup()
    end
end

for _, it in ipairs({ prayer_icon, prayer_top, prayer_bottom }) do
    it:subscribe("mouse.clicked", on_click)
    it:subscribe("mouse.exited.global", hide_popup)
end

sbar.exec(sound .. " alarm-stop")   -- clear any orphaned alarm loop from a prior reload
refresh()
