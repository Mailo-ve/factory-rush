-- UpgradeConfig.lua
-- Owns: all upgrade branch definitions and their effects
-- Each machine type has exactly one upgrade decision: branch A or branch B
-- Choosing one permanently locks the other for the rest of the match
--
-- Descriptions are written from the numbers at the bottom of this file, so
-- changing a value also changes the text players read (upgrade menu, museum).

local MachineConfig = require(script.Parent.MachineConfig)

local UpgradeConfig = {
    Harvester = {
        cost = 150,
        A = {
            name                = "Overclock",
            incomeMultiplier    = 1.5,
        },

        B = {
            name                = "Steady Output",
            selfIncomeOverride  = 40,
        },
    },
    Assembler = {
        cost = 1500,
        A = {
            name                    = "Amplifier",
            -- Tuned so A and B reach the win amount at about the same time.
            -- One upgraded Assembler gives the full effect; more add nothing.
            harvesterMultiplier     = 5.5,
        },
        B = {
            name                    = "Overcharge",
            selfIncomeOverride      = 420,
        },
    },
    Fabricator = {
        cost = 10000,
        A = {
            name            = "Compound Engine",
            compoundRate    = 0.22,
        },
        B = {
            name            = "Early Ignition",
            ticksPerCycle   = 2,
        },
    },
}

-- ─────────────────────────────────────────
-- DESCRIPTIONS (built from the values above)
-- ─────────────────────────────────────────

local function percent(rate : number) : string
    return math.floor(rate * 100 + 0.5) .. "%"
end

local function trim(n : number) : string
    -- 1.5 stays "1.5", 2.0 becomes "2"
    return (string.format("%.2f", n):gsub("%.?0+$", ""))
end

local up, base = UpgradeConfig, MachineConfig

up.Harvester.A.description = string.format(
    "Upgraded Harvesters earn %sx (%s per tick, not %s)",
    trim(up.Harvester.A.incomeMultiplier),
    trim(base.Harvester.baseIncome * up.Harvester.A.incomeMultiplier),
    trim(base.Harvester.baseIncome))

up.Harvester.B.description = string.format(
    "Upgraded Harvesters earn a flat %s per tick (not %s)",
    trim(up.Harvester.B.selfIncomeOverride), trim(base.Harvester.baseIncome))

up.Assembler.A.description = string.format(
    "All your Harvesters earn %sx (not %sx)",
    trim(up.Assembler.A.harvesterMultiplier), trim(base.Assembler.harvesterMultiplier))

up.Assembler.B.description = string.format(
    "Upgraded Assemblers earn %s per tick (not %s)",
    trim(up.Assembler.B.selfIncomeOverride), trim(base.Assembler.baseIncome))

up.Fabricator.A.description = string.format(
    "Upgraded Fabricators add %s of your income per tick (not %s)",
    percent(up.Fabricator.A.compoundRate), percent(base.Fabricator.compoundRate))

up.Fabricator.B.description = string.format(
    "Upgraded Fabricators compound %sx per tick (%s, not %s)",
    trim(up.Fabricator.B.ticksPerCycle),
    percent(base.Fabricator.compoundRate * up.Fabricator.B.ticksPerCycle),
    percent(base.Fabricator.compoundRate))

return UpgradeConfig
