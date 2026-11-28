-- Progression.lua
-- Pure level math shared by the server (grants) and the client (XP bar).
-- Only total XP is saved; the level is always worked out from it here, so
-- level and XP can never disagree.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProgressionConfig = require(ReplicatedStorage.Shared.Config.ProgressionConfig)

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
