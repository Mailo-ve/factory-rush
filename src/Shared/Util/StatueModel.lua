-- StatueModel.lua
-- Shared by the server (statue on the plot) and the client (shop preview)
-- Exposes: create(def) -> a new Model with a PrimaryPart
-- Clones ReplicatedStorage.StatueModels.<def.model> when it exists,
-- otherwise builds a placeholder colored by rarity. The models are
-- display-only, which is why they live in ReplicatedStorage: the client
-- needs them for previews.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StatueConfig = require(ReplicatedStorage.Shared.Config.StatueConfig)

local StatueModel = {}

-- A simple obelisk with a head, colored by rarity
local function buildPlaceholder(style) : Model
    local model = Instance.new("Model")
    local size  = StatueConfig.PLACEHOLDER_SIZE

    local body        = Instance.new("Part")
    body.Name         = "Body"
    body.Anchored     = true
    body.Size         = size
    body.Color        = style.color
    body.Material     = Enum.Material.Metal
    body.Parent       = model

    local head        = Instance.new("Part")
    head.Name         = "Head"
    head.Anchored     = true
    head.Shape        = Enum.PartType.Ball
    head.Size         = Vector3.new(size.X, size.X, size.X)
    head.Color        = style.color
    head.Material     = style.glow and Enum.Material.Neon or Enum.Material.Metal
    head.CFrame       = body.CFrame * CFrame.new(0, size.Y / 2 + size.X / 2 - 0.5, 0)
    head.Parent       = model

    model.PrimaryPart = body
    return model
end

function StatueModel.getStyle(def)
    return StatueConfig.RARITY_STYLE[def.rarity] or StatueConfig.RARITY_STYLE.Common
end

function StatueModel.create(def) : Model
    local folder   = ReplicatedStorage:FindFirstChild(StatueConfig.MODELS_FOLDER)
    local template = folder and folder:FindFirstChild(def.model)
    if template and template:IsA("Model") and template.PrimaryPart then
        return template:Clone()
    end
    return buildPlaceholder(StatueModel.getStyle(def))
end

return StatueModel
