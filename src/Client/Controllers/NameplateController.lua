-- NameplateController.lua
-- Owns: the small "LV 12  SHIFT BOSS" plate above other players' heads
-- Reads: each player's Level and Title attributes (set by ProgressionService)
-- Built on this client only, so each player sees everyone else's plate
-- without the server managing any GUI. Bots have no attributes and get none.
-- Later, cosmetic nameplates (roadmap) restyle this same plate.

local Players           = game:GetService("Players")
local TitleConfig = require(game:GetService("ReplicatedStorage").Shared.Config.TitleConfig)

local UITheme = require(script.Parent.Parent.UITheme)

local localPlayer = Players.LocalPlayer
local COLORS, FONTS = UITheme.COLORS, UITheme.FONTS

-- Display only: where the plate floats and how far away it stays visible
local PLATE_OFFSET   = Vector3.new(0, 3.1, 0)   -- above the default name
local PLATE_DISTANCE = 70

local NameplateController = {}

local function plateText(player : Player) : string
    local level = player:GetAttribute("Level")
    if not level then return "" end
    local title = player:GetAttribute("Title") or ""
    local titleColor = TitleConfig.TIER_COLORS[player:GetAttribute("TitleTier")] or COLORS.amber
    -- RichText lets one label use two colors
    return string.format('<font color="#%s">LV %d</font>  <font color="#%s">%s</font>',
        COLORS.tesla:ToHex(), level, titleColor:ToHex(), string.upper(title))
end

local function attachPlate(player : Player, character : Model)
    local head = character:WaitForChild("Head", 10)
    if not head then return end

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "LevelPlate"
    billboard.Adornee = head
    billboard.Size = UDim2.new(0, 180, 0, 22)
    billboard.StudsOffset = PLATE_OFFSET
    billboard.MaxDistance = PLATE_DISTANCE
    billboard.LightInfluence = 0
    billboard.Parent = head

    local label = UITheme.label(billboard, "Text", plateText(player), FONTS.header, 16)
    label.Size = UDim2.new(1, 0, 1, 0)
    label.RichText = true
    -- a dark outline keeps the text readable against fog and fire
    label.TextStrokeColor3 = COLORS.panel
    label.TextStrokeTransparency = 0.2

    local function refresh()
        label.Text = plateText(player)
    end
    -- Connections on the player outlive this character, so tie them to
    -- the billboard and disconnect when it is destroyed (respawn)
    local levelConn = player:GetAttributeChangedSignal("Level"):Connect(refresh)
    local titleConn = player:GetAttributeChangedSignal("Title"):Connect(refresh)
    billboard.Destroying:Connect(function()
        levelConn:Disconnect()
        titleConn:Disconnect()
    end)
end

local function watchPlayer(player : Player)
    if player == localPlayer then return end   -- your own level is on the badge
    player.CharacterAdded:Connect(function(character)
        attachPlate(player, character)
    end)
    if player.Character then
        task.spawn(attachPlate, player, player.Character)
    end
end

function NameplateController.init()
    Players.PlayerAdded:Connect(watchPlayer)
    for _, player in ipairs(Players:GetPlayers()) do
        watchPlayer(player)
    end
end

return NameplateController
