-- Progression.lua
-- Pure level math shared by the server (grants) and the client (XP bar).
-- Only total XP is saved; the level is always worked out from it here, so
-- level and XP can never disagree.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProgressionConfig = require(ReplicatedStorage.Shared.Config.ProgressionConfig)
local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)  -- Scrap's display name
local ItemConfig        = require(ReplicatedStorage.Shared.Config.ItemConfig)

local Progression = {}

-- XP needed to go from level to level + 1
function Progression.xpToNext(level : number) : number
    return ProgressionConfig.XP_BASE + ProgressionConfig.XP_GROWTH * (level - 1)
end

-- Returns level, XP earned into that level, and XP that level needs.
-- A loop instead of a closed formula: it is easy to read, and even level
-- 200 is only 200 cheap iterations.
function Progression.fromTotalXp(totalXp : number) : (number, number, number)
    local level = 1
    local remaining = totalXp
    local needed = Progression.xpToNext(level)
    while remaining >= needed do
        remaining -= needed
        level += 1
        needed = Progression.xpToNext(level)
    end
    return level, remaining, needed
end

function Progression.levelFromXp(totalXp : number) : number
    return (Progression.fromTotalXp(totalXp))
end

-- Everything reaching this level gives, as a list of
-- { kind = "scrap", amount } or { kind = "item", item, amount }.
-- The single definition of level rewards: ProgressionService grants
-- exactly this list and the level road displays it.
function Progression.rewardsForLevel(level : number)
    local rewards = { { kind = "scrap", amount = ProgressionConfig.SCRAP_PER_LEVEL } }
    if level % ProgressionConfig.KEY_EVERY_LEVELS == 0 then
        table.insert(rewards, { kind = "item", item = ProgressionConfig.KEY_ITEM, amount = 1 })
    end
    local sinceFirst = level - ProgressionConfig.BUNDLE_FIRST_LEVEL
    if sinceFirst >= 0 and sinceFirst % ProgressionConfig.BUNDLE_EVERY_LEVELS == 0 then
        local bundleNumber = sinceFirst // ProgressionConfig.BUNDLE_EVERY_LEVELS   -- 0 for the first
        -- added to the plain Scrap (rewards[1]) so the card reads "+125 Scrap"
        rewards[1].amount += ProgressionConfig.BUNDLE_BASE + ProgressionConfig.BUNDLE_GROWTH * bundleNumber
    end
    for _, extra in ipairs(ProgressionConfig.MILESTONES[level] or {}) do
        table.insert(rewards, extra)
    end
    return rewards
end

-- A level is a milestone when it gives more than the plain Scrap
function Progression.isMilestone(level : number) : boolean
    local rewards = Progression.rewardsForLevel(level)
    return #rewards > 1 or rewards[1].amount > ProgressionConfig.SCRAP_PER_LEVEL
end

-- Short text for one reward, like "25 Scrap" or "1 Disaster Key"
function Progression.describeReward(reward) : string
    if reward.kind == "scrap" then
        return reward.amount .. " " .. DailyRewardConfig.CURRENCY_NAME
    elseif reward.kind == "item" then
        local def = ItemConfig[reward.item]
        return reward.amount .. " " .. (def and def.name or reward.item)
    end
    return reward.name or reward.kind
end

-- Highest title whose win requirement is met
function Progression.titleForWins(wins : number) : string
    local title = ProgressionConfig.TITLES[1].title
    for _, entry in ipairs(ProgressionConfig.TITLES) do
        if wins >= entry.wins then
            title = entry.title
        end
    end
    return title
end

return Progression
