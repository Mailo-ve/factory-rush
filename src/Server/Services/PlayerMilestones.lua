-- PlayerMilestones.lua
-- Owns: the list of "a player just did X" moments that more than one
--       system reacts to (analytics, the first-match guide, badges)
-- Exposes: fire, connect
-- Does not: decide anything. Game code fires a milestone after the
--           action succeeded; each listener decides what it means to it.
--
-- Without this, every hook point would call AnalyticsLogger, then
-- GuideService, then whatever comes next. Here game code calls one thing,
-- and each listener subscribes once in its own init.

local PlayerMilestones = {}

-- Every milestone, and what its info table carries. fire() rejects any
-- other name so a typo fails loudly instead of silently doing nothing.
-- Bots fire milestones too; listeners skip them if they only care about humans.
local NAMES = {
    queued          = true,   -- {}
    leftQueue       = true,   -- {} (pressed the prompt again, or disconnected)
    matchStarted    = true,   -- {} fired for each participant
    machineBought   = true,   -- { padId, machineType }
    machineUpgraded = true,   -- { padId, machineType }
    matchFinished   = true,   -- { isWinner } only players still in at the end
    eventAnnounced  = true,   -- { eventName } fired for each player in the match
    keyUsed         = true,   -- {} a key was used and its event started
    statsChanged    = true,   -- {} wins, streak, XP or earnings may have changed (also fired once on join)
}

local listeners = {}

-- listener(name, player, info)
function PlayerMilestones.connect(listener : (string, any, {[string]: any}) -> ())
    table.insert(listeners, listener)
end

function PlayerMilestones.fire(name : string, player, info : {[string]: any}?)
    assert(NAMES[name], "PlayerMilestones.fire: unknown milestone " .. tostring(name))
    for _, listener in ipairs(listeners) do
        -- task.spawn runs the listener right away, so a listener that does
        -- not yield is finished before fire() returns (the match-end save
        -- relies on that). An error inside it stays in its own thread
        -- instead of breaking the game code that fired the milestone.
        task.spawn(listener, name, player, info or {})
    end
end

return PlayerMilestones
