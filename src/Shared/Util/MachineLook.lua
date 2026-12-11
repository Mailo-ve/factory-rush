-- MachineLook.lua
-- Owns: changing a machine model's appearance (upgrade accents, damage effects)
-- Used by MachineSpawnService (matches) and MuseumService (the museum), so a
-- machine looks the same everywhere. Pure instance edits: no game state.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MachineLookConfig = require(ReplicatedStorage.Shared.Config.MachineLookConfig)

local MachineLook = {}

-- Shows or hides one effect instance. Particle-style effects use Enabled;
-- a Part has no Enabled property, so it is hidden with Transparency instead
local function setEffectVisible(effect : Instance, visible : boolean)
    if effect:IsA("ParticleEmitter")
        or effect:IsA("Fire")
        or effect:IsA("Smoke")
        or effect:IsA("Sparkles")
    then
        effect.Enabled = visible
    elseif effect:IsA("BasePart") then
        effect.Transparency = visible and 0 or 1
        effect.CanCollide   = false
    end
end

-- Toggles every descendant whose name starts with the prefix ("Damage" or
-- "Spark"), so a model can mix as many parts and particles per tier as it wants
function MachineLook.setEffectTierVisible(model : Model, prefix : string, visible : boolean)
    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant.Name:sub(1, #prefix) == prefix then
            setEffectVisible(descendant, visible)
        end
    end
end

-- Lights up the model's Accent parts in the branch color
function MachineLook.applyUpgrade(model : Model, branch : string)
    local color = MachineLookConfig.BRANCH_ACCENT[branch]
    if not color then
        warn("MachineLook.applyUpgrade: unknown branch " .. tostring(branch))
        return
    end

    local prefix = MachineLookConfig.ACCENT_PREFIX
    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant:IsA("BasePart") and descendant.Name:sub(1, #prefix) == prefix then
            descendant.Material = MachineLookConfig.UPGRADED_MATERIAL
            descendant.Color    = color
        end
    end
end

return MachineLook
