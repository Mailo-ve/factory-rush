-- Main.server.lua
-- Boots the server by initializing all Managers and EventHandlers
-- in dependency order. Contains zero game logic.
-- If logic ends up here, it belongs in a Manager or Service instead.

local ServerScriptService = game:GetService("ServerScriptService")
game:GetService("Players").RespawnTime = 5

-- ─────────────────────────────────────────
-- REQUIRE ALL MODULES
-- ─────────────────────────────────────────

-- Initialize RemoteEvents before anything else
require(ServerScriptService.Server.Network.RemoteEventSetup)
-- and the SoundGroups, so server-made sounds and clients can find them
require(game:GetService("ReplicatedStorage").Shared.Util.SoundPlayer).ensureGroups()

local MatchManager          = require(ServerScriptService.Server.Managers.MatchManager)
local MachineEventHandler   = require(ServerScriptService.Server.Network.MachineEventHandler)
local MatchEventHandler     = require(ServerScriptService.Server.Network.MatchEventHandler)
local EconomyEventHandler   = require(ServerScriptService.Server.Network.EconomyEventHandler)

local QueueManager          = require(ServerScriptService.Server.Managers.QueueManager)

local PlayerDataService     = require(ServerScriptService.Server.Services.PlayerDataService)
local PurchaseService       = require(ServerScriptService.Server.Services.PurchaseService)
local KeyMachineService     = require(ServerScriptService.Server.Services.KeyMachineService)
local ShopService           = require(ServerScriptService.Server.Services.ShopService)
local DailyRewardService    = require(ServerScriptService.Server.Services.DailyRewardService)
local DailyRewardEventHandler = require(ServerScriptService.Server.Network.DailyRewardEventHandler)
local StatueEventHandler    = require(ServerScriptService.Server.Network.StatueEventHandler)
local KeyMachineEventHandler = require(ServerScriptService.Server.Network.KeyMachineEventHandler)
local StatueService         = require(ServerScriptService.Server.Services.StatueService)
local ProgressionService    = require(ServerScriptService.Server.Services.ProgressionService)
local LeaderboardService    = require(ServerScriptService.Server.Services.LeaderboardService)
local AnalyticsLogger       = require(ServerScriptService.Server.Services.AnalyticsLogger)
local GuideService          = require(ServerScriptService.Server.Services.GuideService)
local SettingsService       = require(ServerScriptService.Server.Services.SettingsService)
local MuseumService         = require(ServerScriptService.Server.Services.MuseumService)
local StatueHallService     = require(ServerScriptService.Server.Services.StatueHallService)
local ScrapCrateService     = require(ServerScriptService.Server.Services.ScrapCrateService)
local TitleService          = require(ServerScriptService.Server.Services.TitleService)
local FloorService          = require(ServerScriptService.Server.Services.FloorService)
local VictoryEffectService  = require(ServerScriptService.Server.Services.VictoryEffectService)
local ScrapVendorService    = require(ServerScriptService.Server.Services.ScrapVendorService)
local BadgeAwardService     = require(ServerScriptService.Server.Services.BadgeAwardService)

-- Services are not initialized here directly
-- They are initialized by Managers at the correct point in the match lifecycle
-- Requiring them here would bypass that lifecycle and cause errors

-- ─────────────────────────────────────────
-- INITIALIZE IN DEPENDENCY ORDER
-- ─────────────────────────────────────────

-- EventHandlers first — connect listeners before any players can fire events
-- If MatchManager initialized first, a player could theoretically fire
-- MachineEvent before the listener exists
MachineEventHandler.init()
MatchEventHandler.init()
EconomyEventHandler.init()

-- Player data and purchases first — anything that reacts to a player
-- joining can then rely on their data being loaded (or loading)
PlayerDataService.init()
AnalyticsLogger.init()
PurchaseService.init()
KeyMachineService.init()
KeyMachineEventHandler.init()
ShopService.init()
DailyRewardService.init()
DailyRewardEventHandler.init()
StatueService.init()
StatueEventHandler.init()
ProgressionService.init()
LeaderboardService.init()
GuideService.init()
SettingsService.init()
MuseumService.init()
StatueHallService.init()      -- after StatueService (it reuses its shop prompt)
ScrapCrateService.init()
BadgeAwardService.init()      -- before TitleService (it fires the first statsChanged)
TitleService.init()
FloorService.init()
VictoryEffectService.init()
ScrapVendorService.init()

-- MatchManager last — starts listening for players joining
-- By this point all listeners are connected and ready
MatchManager.init()
QueueManager.init()
