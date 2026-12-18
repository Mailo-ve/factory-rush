-- CurrencyService.lua
-- Owns: persistent soft currencies (Scrap) stored in each player's saved data
-- Exposes: getBalance, add, spend, publishAll
-- Each balance is also mirrored to a player attribute ("Currency_<id>") so
-- the client can show it (the Scrap counter in the HUD). Display only.
-- Does not: save by itself. A single action (like a daily claim) can change
--           currency AND other data, and Roblox throttles writes to the same
--           DataStore key, so the caller makes one PlayerDataService.save() at the end.
-- Not to be confused with match money, which EconomyService owns and which
-- resets every match.

local ServerScriptService = game:GetService("ServerScriptService")

local function getPlayerDataService()
    return require(ServerScriptService.Server.Services.PlayerDataService)
end

local CurrencyService = {}

local function publish(player, currencyId : string)
    -- bots never hold currency, and only a real Player can carry attributes
    if typeof(player) ~= "Instance" then return end
    player:SetAttribute("Currency_" .. currencyId, CurrencyService.getBalance(player, currencyId))
end

function CurrencyService.getBalance(player : Player, currencyId : string) : number
    local data = getPlayerDataService().get(player)
    if not data then return 0 end
    return data.currencies[currencyId] or 0
end

-- Returns the new balance, or nil if the player's data is not loaded
function CurrencyService.add(player : Player, currencyId : string, amount : number) : number?
    assert(type(amount) == "number" and amount > 0, "CurrencyService.add: amount must be a positive number")
    local data = getPlayerDataService().get(player)
    if not data then return nil end

    data.currencies[currencyId] = (data.currencies[currencyId] or 0) + amount
    publish(player, currencyId)
    return data.currencies[currencyId]
end

-- Removes amount if the player can afford it. Returns true on success,
-- false (and changes nothing) if the balance is too low or data is missing,
-- so a balance can never go negative.
function CurrencyService.spend(player : Player, currencyId : string, amount : number) : boolean
    assert(type(amount) == "number" and amount >= 0, "CurrencyService.spend: amount must be a non-negative number")
    local data = getPlayerDataService().get(player)
    if not data then return false end

    local balance = data.currencies[currencyId] or 0
    if balance < amount then return false end

    data.currencies[currencyId] = balance - amount
    publish(player, currencyId)
    return true
end

-- Mirrors every saved balance to attributes. Called once the save has loaded.
function CurrencyService.publishAll(player : Player)
    local data = getPlayerDataService().get(player)
    if not data then return end
    for currencyId in pairs(data.currencies) do
        publish(player, currencyId)
    end
end

return CurrencyService
