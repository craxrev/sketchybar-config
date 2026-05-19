local icons = require("icons")
local colors = require("colors")
local settings = require("settings")

local helper = "$CONFIG_DIR/helpers/event_providers/prayer_times/bin/prayer_times"

local cache = nil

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

local prayer_top = sbar.add("item", "widgets.prayer.top", {
    position = "right",
    padding_left = -5,
    width = 0,
    update_freq = 1,
    icon = { drawing = false },
    label = {
        string = "—",
        font = {
            family = settings.font.text,
            style = settings.font.style_map["Bold"],
            size = 10.0,
        },
        align = "right",
        padding_right = settings.paddings,
        y_offset = 5,
    },
})

local prayer_bottom = sbar.add("item", "widgets.prayer.bottom", {
    position = "right",
    padding_left = -5,
    icon = { drawing = false },
    label = {
        string = "—",
        font = {
            family = settings.font.numbers,
            style = settings.font.style_map["Bold"],
            size = 9.0,
        },
        align = "right",
        padding_right = settings.paddings,
        y_offset = -5,
    },
})

local prayer_icon = sbar.add("item", "widgets.prayer.icon", {
    position = "right",
    icon = {
        string = icons.prayer,
        font = { size = 14.0 },
        padding_left = settings.paddings + 2,
        padding_right = settings.paddings + 8,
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

    local bottom_color = (diff <= 1800) and colors.red or colors.white
    prayer_top:set({ label = { string = pick.name .. " " .. fmt_hm(cache[pick.key]) } })
    prayer_bottom:set({ label = { string = sign .. fmt_diff(diff), color = bottom_color } })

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
end

prayer_top:subscribe("routine", tick)
prayer_top:subscribe("forced", tick)

local function hide_popup()
    prayer_bracket:set({ popup = { drawing = false } })
end

local function toggle_popup()
    local drawing = prayer_bracket:query().popup.drawing == "off"
    prayer_bracket:set({ popup = { drawing = drawing } })
end

for _, it in ipairs({ prayer_icon, prayer_top, prayer_bottom }) do
    it:subscribe("mouse.clicked", toggle_popup)
    it:subscribe("mouse.exited.global", hide_popup)
end

refresh()
