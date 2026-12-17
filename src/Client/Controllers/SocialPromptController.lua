-- SocialPromptController.lua
-- Owns: the "Invite friends" button on the end-of-match screen and the
--       once-per-session favorite prompt after a win
-- Exposes: init
-- Does not: reward anything. Rewarding invites, likes or favorites is
--           against Roblox's rules; these only ask at a good moment.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService     = game:GetService("SocialService")
local AvatarEditorService = game:GetService("AvatarEditorService")

local SocialConfig = require(ReplicatedStorage.Shared.Config.SocialConfig)
local GameState    = require(ReplicatedStorage.Shared.State.GameState)
local MatchEvent   = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("MatchEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local SocialPromptController = {}

local favoriteAsked = false

-- Invites can be unavailable (some platforms, some account settings), and
-- the check is a web call that can fail, so it is wrapped in pcall
local function canInvite() : boolean
    local ok, result = pcall(SocialService.CanSendGameInviteAsync, SocialService, player)
    return ok and result == true
end

local function askToFavorite()
    if favoriteAsked or not SocialConfig.FAVORITE_PROMPT_ENABLED then return end
    favoriteAsked = true
    task.spawn(function()
        -- the results open after the victory effect; never cover either
        local winScreen = playerGui:WaitForChild("WinScreen")
        if not winScreen.Enabled then
            winScreen:GetPropertyChangedSignal("Enabled"):Wait()
        end
        task.wait(SocialConfig.FAVORITE_PROMPT_DELAY)
        -- pcall: an unsupported use of the API must never break the client
        pcall(AvatarEditorService.PromptSetFavorite, AvatarEditorService,
            game.PlaceId, Enum.AvatarItemType.Asset, true)
    end)
end

function SocialPromptController.init()
    local winScreen = playerGui:WaitForChild("WinScreen")
    local button = winScreen:WaitForChild("Overlay"):WaitForChild("Card"):WaitForChild("InviteButton")
    button.Text = SocialConfig.INVITE_BUTTON_TEXT

    button.Activated:Connect(function()
        pcall(SocialService.PromptGameInvite, SocialService, player)
    end)

    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" then return end
        if payload.action == "STATE_CHANGED" and payload.newState == GameState.ENDING then
            button.Visible = false
            -- the check yields, so it runs on its own thread
            task.spawn(function()
                button.Visible = canInvite()
            end)
        elseif payload.action == "GAME_WON" and payload.winnerName == player.DisplayName then
            askToFavorite()
        end
    end)
end

return SocialPromptController
