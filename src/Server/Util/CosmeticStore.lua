-- CosmeticStore.lua
-- Owns: the rules for buying, owning and equipping one kind of cosmetic
-- Exposes: CosmeticStore.new(options), store:init(), store:getEquipped(player)
-- Does not: know what the cosmetic does. The service that makes the store
--           decides what happens with the equipped item.
--
-- Two kinds of ownership:
--   cost        bought with Scrap, saved in data[savedField].owned
--   gamePassId  owned on Roblox's side, checked once per session; a purchase
--               made right now arrives through PromptGamePassPurchaseFinished
-- An item with neither is free. The first item must be free: it is the default.
--
-- This is a class: new() returns a table whose metatable points back here
-- (__index), so every store shares these functions but has its own state.

local MarketplaceService  = game:GetService("MarketplaceService")
local Players             = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local PlayerDataService   = require(ServerScriptService.Server.Services.PlayerDataService)
local CurrencyService     = require(ServerScriptService.Server.Services.CurrencyService)
local NotificationService = require(ServerScriptService.Server.Services.NotificationService)
local AnalyticsLogger     = require(ServerScriptService.Server.Services.AnalyticsLogger)

local CosmeticStore = {}
CosmeticStore.__index = CosmeticStore

local DATA_WAIT_TIMEOUT = 15

-- options:
--   items         the config list, first one free
--   savedField    key in the save: { owned = {}, equipped = false }
--   remote        RemoteEvent for READY / BUY / EQUIP and STATE
--   currencyId    what cost is paid in
--   analyticsName prefix for the Scrap spending report
function CosmeticStore.new(options)
    local self = setmetatable({
        options   = options,
        byId      = {},
        passOwned = {},   -- [userId] = { [itemId] = true }, this session
    }, CosmeticStore)
    for _, item in ipairs(options.items) do
        self.byId[item.id] = item
    end
    return self
end

-- ─────────────────────────────────────────
-- OWNERSHIP
-- ─────────────────────────────────────────

local function isFree(item) : boolean
    return item.cost == nil and item.gamePassId == nil
end

function CosmeticStore:_owns(player : Player, item, data) : boolean
    if isFree(item) then return true end
    if item.gamePassId then
        local owned = self.passOwned[player.UserId]
        return owned ~= nil and owned[item.id] == true
    end
    return data[self.options.savedField].owned[item.id] == true
end

-- A failed check (Roblox down) only makes the item look unowned until the
-- player rejoins; it never grants anything by mistake.
function CosmeticStore:_loadPasses(player : Player)
    local owned = {}
    for _, item in ipairs(self.options.items) do
        if item.gamePassId and item.gamePassId ~= 0 then
            local ok, result = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, item.gamePassId)
            if ok and result then owned[item.id] = true end
        end
    end
    if player.Parent ~= Players then return end   -- left while we were asking
    -- keep a pass bought while the checks were still running
    for id in pairs(self.passOwned[player.UserId] or {}) do owned[id] = true end
    self.passOwned[player.UserId] = owned
end

-- The equipped item, or the default if it is missing or no longer owned
function CosmeticStore:getEquipped(player : Player)
    local default = self.options.items[1]
    local data = PlayerDataService.get(player)
    if not data then return default end
    local equipped = data[self.options.savedField].equipped
    local item = equipped and self.byId[equipped]
    return item and self:_owns(player, item, data) and item or default
end

-- ─────────────────────────────────────────
-- STATE, BUY, EQUIP
-- ─────────────────────────────────────────

function CosmeticStore:_sendState(player : Player)
    local data = PlayerDataService.get(player)
    if not data then return end
    local owned = {}
    for _, item in ipairs(self.options.items) do
        owned[item.id] = self:_owns(player, item, data)
    end
    self.options.remote:FireClient(player, {
        action   = "STATE",
        owned    = owned,
        equipped = self:getEquipped(player).id,
        balance  = CurrencyService.getBalance(player, self.options.currencyId),
    })
end

function CosmeticStore:_equip(player : Player, item)
    local data = PlayerDataService.get(player)
    if not data then return end
    data[self.options.savedField].equipped = if isFree(item) then false else item.id
    PlayerDataService.save(player)
end

function CosmeticStore:_onEquipRequest(player : Player, id)
    local data = PlayerDataService.get(player)
    local item = type(id) == "string" and self.byId[id]
    if not data or not item or not self:_owns(player, item, data) then return end
    self:_equip(player, item)
    self:_sendState(player)
end

function CosmeticStore:_onBuyRequest(player : Player, id)
    local data = PlayerDataService.get(player)
    local item = type(id) == "string" and self.byId[id]
    if not data or not item then return end

    if self:_owns(player, item, data) then
        NotificationService.notify(player, "You already own " .. item.name, "info")
        return
    end

    if item.gamePassId then
        if item.gamePassId == 0 then
            NotificationService.notify(player, item.name .. " is coming soon", "info")
        else
            MarketplaceService:PromptGamePassPurchase(player, item.gamePassId)
        end
        return
    end

    if not CurrencyService.spend(player, self.options.currencyId, item.cost) then
        NotificationService.notify(player, "Not enough Scrap", "error")
        self:_sendState(player)
        return
    end
    data[self.options.savedField].owned[item.id] = true
    AnalyticsLogger.scrapSpent(player, item.cost, self.options.analyticsName .. "_" .. item.id)
    self:_equip(player, item)   -- saves the purchase too
    NotificationService.notify(player, "Bought and equipped " .. item.name, "info")
    self:_sendState(player)
end

function CosmeticStore:_onPassPurchased(player : Player, passId : number)
    for _, item in ipairs(self.options.items) do
        if item.gamePassId == passId and passId ~= 0 then
            self.passOwned[player.UserId] = self.passOwned[player.UserId] or {}
            self.passOwned[player.UserId][item.id] = true
            self:_equip(player, item)
            NotificationService.notify(player, "Thanks! " .. item.name .. " is yours and equipped.", "info", 5)
            self:_sendState(player)
        end
    end
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

function CosmeticStore:init()
    self.options.remote.OnServerEvent:Connect(function(player : Player, payload)
        if typeof(payload) ~= "table" then return end
        if payload.action == "READY" then
            self:_sendState(player)
        elseif payload.action == "BUY" then
            self:_onBuyRequest(player, payload.id)
        elseif payload.action == "EQUIP" then
            self:_onEquipRequest(player, payload.id)
        end
    end)

    MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
        if purchased then self:_onPassPurchased(player, passId) end
    end)

    local function onPlayerAdded(player : Player)
        self:_loadPasses(player)
        if PlayerDataService.waitForData(player, DATA_WAIT_TIMEOUT) then
            self:_sendState(player)
        end
    end
    Players.PlayerAdded:Connect(onPlayerAdded)
    Players.PlayerRemoving:Connect(function(player)
        self.passOwned[player.UserId] = nil
    end)
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(onPlayerAdded, player)
    end
end

return CosmeticStore
