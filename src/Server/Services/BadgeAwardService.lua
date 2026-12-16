-- BadgeAwardService.lua
-- Owns: deciding when a player earned a Roblox badge, and awarding it
-- Exposes: init
-- Does not: save anything. Roblox remembers who owns each badge, so a
--           second list in our save could only drift out of sync.
--
-- It only listens to PlayerMilestones, so no game code knows badges exist.
-- (Named BadgeAwardService because Roblox's own service is BadgeService.)

local BadgeService        = game:GetService("BadgeService")
local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local RunService          = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local BadgeConfig = require(ReplicatedStorage.Shared.Config.BadgeConfig)
local Progression = require(ReplicatedStorage.Shared.Util.Progression)

local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)
local PlayerDataService  = require(ServerScriptService.Server.Services.PlayerDataService)
local PlayerMilestones   = require(ServerScriptService.Server.Services.PlayerMilestones)

local BadgeAwardService = {}

-- [userId] = { [badge id] = true } for badges already handled this session,
-- so the same badge is not requested after every match
local handled = {}

-- ─────────────────────────────────────────
-- AWARDING
-- ─────────────────────────────────────────

-- One try. Returns true when there is nothing left to do for this player.
local function tryAward(player : Player, def) : boolean
    -- pcall runs a function and catches its error, because these calls go
    -- over the network and throw when Roblox is having trouble
    local checked, owned = pcall(BadgeService.UserHasBadgeAsync, BadgeService, player.UserId, def.badgeId)
    if not checked then return false end
    if owned then return true end

    local ok, awarded = pcall(BadgeService.AwardBadgeAsync, BadgeService, player.UserId, def.badgeId)
    return ok and awarded == true
end

-- Yields while talking to Roblox; PlayerMilestones runs listeners in their
-- own thread, so award() spawns one per badge and the game never waits.
local function award(player : Player, def)
    local done = handled[player.UserId]
    if not done then
        done = {}
        handled[player.UserId] = done
    end
    if done[def.id] then return end
    done[def.id] = true   -- set before yielding, so two triggers cannot both award

    if RunService:IsStudio() then
        print("BadgeAwardService: " .. player.Name .. " earned " .. def.id .. " (not awarded in Studio)")
        return
    end
    if not def.badgeId then return end

    task.spawn(function()
        for attempt = 1, BadgeConfig.AWARD_ATTEMPTS do
            if player.Parent ~= Players then return end   -- must be in the server to get it
            if tryAward(player, def) then return end
            if attempt < BadgeConfig.AWARD_ATTEMPTS then task.wait(BadgeConfig.RETRY_DELAY) end
        end
        warn("BadgeAwardService: could not award " .. def.id .. " to " .. player.Name)
    end)
end

-- ─────────────────────────────────────────
-- RULES
-- ─────────────────────────────────────────

-- One check per rule kind that is read from the save
local STAT_RULES = {
    joined    = function() return true end,
    wins      = function(rule, data) return (data.savedWins or 0) >= rule.amount end,
    winStreak = function(rule, data) return data.stats.bestWinStreak >= rule.amount end,
    level     = function(rule, data) return Progression.levelFromXp(data.progression.xp) >= rule.amount end,
}

local function checkStats(player : Player)
    local data = PlayerDataService.get(player)
    if not data then return end
    for _, def in ipairs(BadgeConfig.BADGES) do
        local check = STAT_RULES[def.rule.kind]
        if check and check(def.rule, data) then award(player, def) end
    end
end

local function checkMilestone(player : Player, name : string, info)
    for _, def in ipairs(BadgeConfig.BADGES) do
        local rule = def.rule
        if rule.kind == "milestone" and rule.name == name
            and (not rule.machineType or rule.machineType == info.machineType) then
            award(player, def)
        end
    end
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

-- Call before TitleService.init, which fires the first statsChanged.
function BadgeAwardService.init()
    PlayerMilestones.connect(function(name, player, info)
        if not ParticipantService.isHuman(player) or player.Parent ~= Players then return end
        if name == "statsChanged" then
            checkStats(player)
        else
            checkMilestone(player, name, info)
        end
    end)

    Players.PlayerRemoving:Connect(function(player)
        handled[player.UserId] = nil
    end)
end

return BadgeAwardService
