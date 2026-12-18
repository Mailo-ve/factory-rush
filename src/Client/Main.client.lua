-- Main.client.lua
-- Boots the client in dependency order
-- UIBuilder runs first so all UI elements exist before UIService connects events
-- PadController runs last since it needs the server to spawn plots first

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

ReplicatedStorage:WaitForChild("Shared")

local UIBuilder     = require(Players.LocalPlayer
    .PlayerScripts.Client.UIBuilder)
local UIService     = require(Players.LocalPlayer
    .PlayerScripts.Client.Services.UIService)
local PadController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.PadController)
local SprintController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.SprintController)
local StatueController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.StatueController)
local DailyRewardController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.DailyRewardController)
local OverdriveController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.OverdriveController)

local ProgressionController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.ProgressionController)
local SafeZoneController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.SafeZoneController)
local LavaFloorController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.LavaFloorController)
local NameplateController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.NameplateController)
local GuideController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.GuideController)
local SoundController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.SoundController)
local SettingsController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.SettingsController)
local SocialPromptController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.SocialPromptController)
local LiveEventController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.LiveEventController)
local TitleController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.TitleController)
local CosmeticsController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.CosmeticsController)
local VictoryEffectController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.VictoryEffectController)
local MachineGearController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.MachineGearController)
local MachineAnimationController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.MachineAnimationController)
local ScrapVendorController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.ScrapVendorController)
local KeyShopController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.KeyShopController)
local ChaosConsoleController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.ChaosConsoleController)
local FreezeController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.FreezeController)
local RivalPromptController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.RivalPromptController)
local ScrapCounterController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.ScrapCounterController)
local OverclockController = require(Players.LocalPlayer
    .PlayerScripts.Client.Controllers.OverclockController)

-- Build all UI elements before anything tries to reference them
UIBuilder.build()

-- Connect server event listeners
UIService.init()

-- Start watching for plot and connecting world interactions
PadController.init()

SprintController.init()

DailyRewardController.init()

StatueController.init()

OverdriveController.init()

ProgressionController.init()
ScrapCounterController.init()   -- the top-right mirror of the level badge

NameplateController.init()

SafeZoneController.init()

LavaFloorController.init()

GuideController.init()

SoundController.init()

-- after SoundController: the saved options are applied to its sound groups
SettingsController.init()

SocialPromptController.init()

LiveEventController.init()

TitleController.init()

CosmeticsController.init()

VictoryEffectController.init()

MachineGearController.init()
MachineAnimationController.init()

ScrapVendorController.init()
KeyShopController.init()

-- PvP (these do nothing while SabotageConfig.ENABLED is false)
ChaosConsoleController.init()
FreezeController.init()
RivalPromptController.init()
OverclockController.init()
