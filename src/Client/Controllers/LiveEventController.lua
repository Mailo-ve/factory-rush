-- LiveEventController.lua
-- Owns: the live event strip under the lobby status card
-- Exposes: init
-- Display only: the server applies the boost when it grants Scrap.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ScrapBoost = require(ReplicatedStorage.Shared.Util.ScrapBoost)

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local LiveEventController = {}

-- "5d 3h" or "3h 20m" or "12m"
local function formatLeft(seconds : number) : string
    local days = seconds // 86400
    local hours = (seconds % 86400) // 3600
    local minutes = (seconds % 3600) // 60
    if days > 0 then return days .. "d " .. hours .. "h" end
    if hours > 0 then return hours .. "h " .. minutes .. "m" end
    return math.max(minutes, 1) .. "m"
end

function LiveEventController.init()
    local banner = playerGui:WaitForChild("LobbyStatus"):WaitForChild("Card"):WaitForChild("EventBanner")
    local label = banner:WaitForChild("Label")

    task.spawn(function()
        while true do
            local active = ScrapBoost.active()
            banner.Visible = active
            if active then
                label.Text = ScrapBoost.title() .. "  |  ENDS IN " .. formatLeft(ScrapBoost.secondsLeft())
            end
            task.wait(30)
        end
    end)
end

return LiveEventController
