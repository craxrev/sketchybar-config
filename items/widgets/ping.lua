local icons = require("icons")
local colors = require("colors")
local settings = require("settings")

-- Execute the event provider binary which provides the event "network_latency_update" for
-- the ping data.
sbar.exec(
    "killall network_latency >/dev/null; $CONFIG_DIR/helpers/event_providers/network_latency/bin/network_latency 1.1.1.1 network_latency_update")

local low_ping = 0;
local high_ping = 500;

local ping = sbar.add("graph", "widgets.ping", 42, {
    position = "right",
    graph = { color = colors.blue },
    background = {
        height = 22,
        color = { alpha = 0 },
        border_color = { alpha = 0 },
        drawing = true,
    },
    icon = { string = icons.ping.public },
    label = {
        string = "??? ms",
        font = {
            family = settings.font.numbers,
            style = settings.font.style_map["Bold"],
            size = 9.0,
        },
        align = "right",
        padding_right = 0,
        width = 0,
        y_offset = 4
    },
    padding_right = settings.paddings + 6
})

ping:subscribe("network_latency_update", function(env)
    -- Available: env.local_latency, env.public_latency
    local latency = tonumber(env.local_latency)
    local normalized = (latency - low_ping) / (high_ping - low_ping)
    ping:push({ normalized })

    local color = colors.blue
    if normalized > .3 then
        if normalized < .6 then
            color = colors.yellow
        elseif normalized < .8 then
            color = colors.orange
        else
            color = colors.red
        end
    end

    ping:set({
        graph = { color = color },
        label = env.local_latency .. " ms",
    })
end)

sbar.add("bracket", "widgets.ping.bracket", { ping.name }, {
    background = { color = colors.bg1 },
})

sbar.add("item", "widgets.ping.padding", {
    position = "right",
    width = settings.group_paddings
})
