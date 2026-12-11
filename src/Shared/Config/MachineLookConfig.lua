-- MachineLookConfig.lua
-- Owns: how machines look as they evolve (visual only, no gameplay numbers)
-- MachineLook (Shared/Util) applies these; matches and the Machine Museum
-- both use it, so the two always look the same.

return {
    -- Parts whose name starts with this prefix light up when upgraded
    ACCENT_PREFIX = "Accent",

    -- Accent color per upgrade branch, the same for every machine type, so a
    -- player can read a rival's choice at a glance: warm A, cool B.
    -- A is the "more output" branch, B the "change how it works" branch.
    BRANCH_ACCENT = {
        A = Color3.fromRGB(255, 165, 40),    -- amber
        B = Color3.fromRGB(60, 170, 255),    -- electric blue
    },
    UPGRADED_MATERIAL = Enum.Material.Neon,
}
