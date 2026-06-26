-- Single source for app-name -> sketchybar-app-font glyph resolution.
-- app_icons is keyed on app display names; both items/spaces.lua (name from the
-- WM event) and items/media.lua (name resolved from a bundle id) call this so the
-- Default fallback lives in one place.
local app_icons = require("helpers.app_icons")

return function(name)
    local lookup = name and app_icons[name]
    return ((lookup == nil) and app_icons["Default"]) or lookup
end
