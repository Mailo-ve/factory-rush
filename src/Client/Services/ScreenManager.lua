-- ScreenManager.lua
-- Owns: which popup window is open. Only one at a time: opening one
--       closes the other, so windows never stack or clash.
-- Exposes: register, open, close, closeAll, isOpen, anyOpen, waitUntilClear
-- Does not: build windows (UITheme.window does) or know what is in them.
--
-- Every popup (daily reward, statue shop, level road, machine panel)
-- registers here and opens and closes through here, never by setting
-- its ScreenGui.Enabled directly.

local UITheme = require(script.Parent.Parent.UITheme)

local ScreenManager = {}

-- [name] = { gui : ScreenGui, onClose : (() -> ())? }
local windows = {}
local openName = nil

-- Fires whenever no window is open anymore (for things that wait their
-- turn, like the level-up popup)
local clearedEvent = Instance.new("BindableEvent")

-- onClose runs every time the window closes, however it was closed
-- (its own X, another window opening, a match starting)
function ScreenManager.register(name : string, gui : ScreenGui, onClose : (() -> ())?)
    windows[name] = { gui = gui, onClose = onClose }
    gui.Enabled = false
end

function ScreenManager.close(name : string)
    local window = windows[name]
    if not window or not window.gui.Enabled then return end
    window.gui.Enabled = false
    if openName == name then
        openName = nil
    end
    if window.onClose then
        window.onClose()
    end
    if openName == nil then
        clearedEvent:Fire()
    end
end

function ScreenManager.open(name : string)
    local window = windows[name]
    if not window then
        warn("ScreenManager: no window registered as " .. tostring(name))
        return
    end
    if openName == name then return end
    if openName then
        -- set the new name first so closing the old one does not
        -- announce "nothing open" for a moment
        local previous = openName
        openName = name
        ScreenManager.close(previous)
    end
    openName = name
    window.gui.Enabled = true

    local card = window.gui:FindFirstChild("Card", true)
    local pop = card and card:FindFirstChild("PopScale")
    if pop then
        UITheme.popIn(pop)
    end
end

function ScreenManager.closeAll()
    if openName then
        ScreenManager.close(openName)
    end
end

function ScreenManager.isOpen(name : string) : boolean
    return openName == name
end

function ScreenManager.anyOpen() : boolean
    return openName ~= nil
end

-- Yields until no window is open (returns at once if none is)
function ScreenManager.waitUntilClear()
    while openName ~= nil do
        clearedEvent.Event:Wait()
    end
end

return ScreenManager
