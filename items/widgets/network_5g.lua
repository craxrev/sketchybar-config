local icons = require("icons")
local colors = require("colors")
local settings = require("settings")

-- Router status page (SimCom/ZLT) exposes the current cellular RAT via an
-- unauthenticated JSON endpoint. cmd 113 = GET_SYS_STATUS.
local function rpc(cmd)
    return "curl -sk -m 8 -X POST 'https://192.168.0.1/cgi-bin/http.cgi' " ..
        "-H 'Content-Type: application/json' " ..
        "--data '{\"cmd\":" .. cmd .. ",\"method\":\"GET\",\"sessionId\":\"\"}'"
end
local query = rpc(113) -- GET_SYS_STATUS: network_type_str + signal_lvl

-- Device's number of signal bars (cmd 80 INIT_PAGE -> ledNumber, valid 3/4/5).
-- The router itself defaults to 5 when unknown; we read it once at startup.
local max_lvl = 5
sbar.exec(rpc(80), function(result)
    local n = tonumber(result and result.ledNumber)
    if n == 3 or n == 4 or n == 5 then max_lvl = n end
end)

local cellular = sbar.add("item", "widgets.network_5g", {
    position = "right",
    icon = {
        string = icons.cellular,
        font = { style = settings.font.style_map["Regular"], size = 16.0 },
        color = colors.grey,
    },
    label = {
        string = "...",
        font = {
            family = settings.font.numbers,
            style = settings.font.style_map["Bold"],
            size = 12.0,
        },
    },
    update_freq = 10,
})

-- Single-glyph strength meter; signal_lvl is scaled to 5 visual steps (0..4).
local bars = { "▁", "▃", "▅", "▆", "█" }

cellular:subscribe({ "routine", "system_woke", "wifi_change" }, function()
    sbar.exec(query, function(result)
        -- SbarLua decodes JSON stdout into a table; "network_type_str" is the RAT.
        local raw = result and result.network_type_str

        local mode = "—"
        local color = colors.grey
        if raw and raw ~= "" then
            if raw:find("5G") then
                mode, color = "5G", colors.green
            elseif raw:find("4G") or raw:find("LTE") then
                mode, color = "4G", colors.blue
            elseif raw:find("3G") or raw:find("WCDMA") or raw:find("HSPA") then
                mode, color = "3G", colors.orange
            elseif raw:find("2G") or raw:find("GSM") or raw:find("EDGE") then
                mode, color = "2G", colors.red
            else
                mode, color = raw, colors.yellow
            end
        end

        local label = mode
        local lvl = tonumber(result and result.signal_lvl)
        if mode ~= "—" and lvl then
            local idx = math.floor(lvl / max_lvl * 4 + 0.5)
            if idx < 0 then idx = 0 elseif idx > 4 then idx = 4 end
            label = mode .. " " .. bars[idx + 1]
        end

        cellular:set({
            icon = { color = color },
            label = { string = label, color = color },
        })
    end)
end)

-- Click to open the router admin page.
cellular:subscribe("mouse.clicked", function()
    sbar.exec("open https://192.168.0.1")
end)

sbar.add("bracket", "widgets.network_5g.bracket", { cellular.name }, {
    background = { color = colors.bg1 },
})

sbar.add("item", "widgets.network_5g.padding", {
    position = "right",
    width = settings.group_paddings,
})
