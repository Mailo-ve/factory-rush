-- CurrencyService.lua
-- Owns: persistent soft currencies (Scrap) stored in each player's saved data
-- Exposes: getBalance, add, spend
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
    return true
end

return CurrencyService
