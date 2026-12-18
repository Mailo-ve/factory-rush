-- RivalPromptController.lua
-- Owns: which machine prompts this player sees, with PvP on.
--   On your own plot:   Service and Upgrade, never Break.
--   On a rival's plot:  only Break (their Service and Upgrade did nothing
--                       for you anyway).
-- Exposes: init
-- Does not: break anything. Every machine has all three prompts on the
--           server; ProximityPrompt.Enabled set here only changes this
--           player's screen. The server still checks who used which prompt.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SabotageConfig = require(ReplicatedStorage.Shared.Config.SabotageConfig)

local RivalPromptController = {}

local player = Players.LocalPlayer

local OWNER_ONLY = { ServicePrompt = true, UpgradePrompt = true }
local RIVAL_ONLY = { BreakPrompt = true }

-- The plot model a descendant of workspace.Plots belongs to
local function plotOf(instance : Instance, plotsFolder : Instance) : Instance?
    local current = instance
    while current and current.Parent ~= plotsFolder do
        current = current.Parent
    end
    return current
end

local function apply(prompt : Instance, plotsFolder : Instance)
    if not prompt:IsA("ProximityPrompt") then return end
    if not OWNER_ONLY[prompt.Name] and not RIVAL_ONLY[prompt.Name] then return end

    local plot = plotOf(prompt, plotsFolder)
    local ownerValue = plot and (plot:FindFirstChild("OwnerId") or plot:WaitForChild("OwnerId", 5))
    if not ownerValue or not prompt.Parent then return end

    local mine = ownerValue.Value == tostring(player.UserId)
    if RIVAL_ONLY[prompt.Name] then
        prompt.Enabled = not mine
    else
        prompt.Enabled = mine
    end
end

function RivalPromptController.init()
    if not SabotageConfig.ENABLED then return end
    task.spawn(function()
        local plotsFolder = workspace:WaitForChild("Plots")
        -- DescendantAdded also fires when a machine streams back in
        plotsFolder.DescendantAdded:Connect(function(descendant)
            if descendant:IsA("ProximityPrompt") then
                task.spawn(apply, descendant, plotsFolder)
            end
        end)
        for _, descendant in ipairs(plotsFolder:GetDescendants()) do
            if descendant:IsA("ProximityPrompt") then
                task.spawn(apply, descendant, plotsFolder)
            end
        end
    end)
end

return RivalPromptController
