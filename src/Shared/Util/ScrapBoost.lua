-- ScrapBoost.lua
-- Owns: whether a Scrap boost event is running, from LiveEventConfig
-- Exposes: multiplier, apply, active, secondsLeft
-- The server uses it to grant; the client only to show the banner.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LiveEventConfig   = require(ReplicatedStorage.Shared.Config.LiveEventConfig)

local ScrapBoost = {}

local BOOST = LiveEventConfig.SCRAP_BOOST

function ScrapBoost.active(now : number?) : boolean
    now = now or os.time()
    return BOOST.enabled and now >= BOOST.startsAt and now < BOOST.endsAt
end

function ScrapBoost.multiplier() : number
    return ScrapBoost.active() and BOOST.multiplier or 1
end

-- A Scrap amount with the boost applied, rounded down
function ScrapBoost.apply(amount : number) : number
    return math.floor(amount * ScrapBoost.multiplier())
end

function ScrapBoost.secondsLeft() : number
    return math.max(BOOST.endsAt - os.time(), 0)
end

function ScrapBoost.title() : string
    return BOOST.title
end

return ScrapBoost
