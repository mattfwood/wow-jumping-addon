-- Upgrades: definitions, costs, unlocks and purchasing.
--
-- To add an upgrade, append an entry to ns.UPGRADES. `effect(level)` returns
-- the upgrade's value at a level; gameplay code reads it with ns.GetEffect.
-- An optional `unlockAt` hides it behind a lifetime-coins goal.

local _, ns = ...

ns.COMBO_WINDOW = 1.5      -- seconds after landing to jump again and keep a combo
ns.COMBO_MAX_STACKS = 10   -- base combo stacks beyond the first jump that count
ns.CRIT_MULTIPLIER = 10    -- base crit payout
ns.CASHOUT_MIN_COMBO = 20  -- combos this long or longer pay Combo Cashout

ns.UPGRADES = {
    {
        id = "springBoots",
        name = "Spring Boots",
        icon = "Interface\\Icons\\INV_Boots_02",
        desc = "Each jump earns more coins.",
        baseCost = 20,
        growth = 1.33,
        effect = function(level) return 1 + level end,
        formatEffect = function(v)
            return ns.FormatNumber(v) .. " per jump"
        end,
    },
    {
        id = "rhythm",
        name = "Rhythm",
        icon = "Interface\\Icons\\Ability_Rogue_Sprint",
        desc = string.format(
            "Jump again within %.1fs of landing to build a combo. Each stack adds a bonus "
                .. "(up to %d stacks, more with Momentum).",
            ns.COMBO_WINDOW, ns.COMBO_MAX_STACKS),
        baseCost = 100,
        growth = 1.45,
        effect = function(level) return 0.01 * level end,
        formatEffect = function(v)
            return "+" .. ns.FormatPercent(v) .. " per combo stack"
        end,
    },
    {
        id = "luckyLanding",
        name = "Lucky Landing",
        icon = "Interface\\Icons\\INV_Misc_Coin_01",
        desc = string.format("Chance for a jump to crit, paying %dx coins (more with Heavy Landing).",
            ns.CRIT_MULTIPLIER),
        baseCost = 300,
        growth = 1.7,
        maxLevel = 20,
        effect = function(level) return 0.01 * level end,
        formatEffect = function(v)
            return ns.FormatPercent(v) .. " crit chance"
        end,
    },
    {
        id = "momentum",
        name = "Momentum",
        icon = "Interface\\Icons\\Spell_Nature_Swiftness",
        desc = "Raises the combo stack cap, so long combos keep growing.",
        unlockAt = 5000,
        baseCost = 2000,
        growth = 1.6,
        maxLevel = 10,
        effect = function(level) return 2 * level end,
        formatEffect = function(v)
            return string.format("%d max combo stacks", ns.COMBO_MAX_STACKS + v)
        end,
    },
    {
        id = "heavyLanding",
        name = "Heavy Landing",
        icon = "Interface\\Icons\\Ability_Warrior_Charge",
        desc = "Crits pay more.",
        unlockAt = 10000,
        baseCost = 10000,
        growth = 1.8,
        maxLevel = 20,
        effect = function(level) return 2 * level end,
        formatEffect = function(v)
            return string.format("%dx crit payout", ns.CRIT_MULTIPLIER + v)
        end,
    },
    {
        id = "comboCashout",
        name = "Combo Cashout",
        icon = "Interface\\Icons\\INV_Misc_Coin_02",
        desc = string.format("When a combo of %d+ ends, get a bonus based on the coins it earned.",
            ns.CASHOUT_MIN_COMBO),
        unlockAt = 50000,
        baseCost = 40000,
        growth = 1.9,
        maxLevel = 20,
        effect = function(level) return 0.05 * level end,
        formatEffect = function(v)
            return "+" .. ns.FormatPercent(v) .. " of a long combo's coins"
        end,
    },
}

ns.UPGRADES_BY_ID = {}
for _, def in ipairs(ns.UPGRADES) do
    ns.UPGRADES_BY_ID[def.id] = def
end

-- Clamped to maxLevel, so lowering a max in a balance change can't leave old
-- saves above it.
function ns.GetLevel(id)
    local level = ns.db.upgrades[id] or 0
    local max = ns.UPGRADES_BY_ID[id].maxLevel
    if max and level > max then return max end
    return level
end

function ns.GetEffect(id)
    return ns.UPGRADES_BY_ID[id].effect(ns.GetLevel(id))
end

function ns.IsMaxed(id)
    local def = ns.UPGRADES_BY_ID[id]
    return def.maxLevel ~= nil and ns.GetLevel(id) >= def.maxLevel
end

-- Unlocked once lifetime coins reach `unlockAt`. Anything already owned stays
-- unlocked (for example after a balance change raises the threshold).
function ns.IsUnlocked(id)
    local def = ns.UPGRADES_BY_ID[id]
    return not def.unlockAt or ns.db.lifetimeCoins >= def.unlockAt or ns.GetLevel(id) > 0
end

-- Cost to buy the next level.
function ns.GetCost(id)
    local def = ns.UPGRADES_BY_ID[id]
    return math.floor(def.baseCost * def.growth ^ ns.GetLevel(id))
end

function ns.CanBuy(id)
    return ns.IsUnlocked(id) and not ns.IsMaxed(id) and ns.db.coins >= ns.GetCost(id)
end

function ns.Buy(id)
    if not ns.CanBuy(id) then return false end
    ns.db.coins = ns.db.coins - ns.GetCost(id)
    ns.db.upgrades[id] = ns.GetLevel(id) + 1
    ns.Fire("UPGRADE_BOUGHT", id)
    ns.Fire("COINS_CHANGED")
    return true
end

-------------------------------------------------------------------------------
-- Effects other modules read
-------------------------------------------------------------------------------

function ns.GetMaxStacks()
    return ns.COMBO_MAX_STACKS + ns.GetEffect("momentum")
end

function ns.GetCritMultiplier()
    return ns.CRIT_MULTIPLIER + ns.GetEffect("heavyLanding")
end

-- Bonus paid when a combo ends: a share of the coins the combo earned.
function ns.CalculateCashout(combo, comboCoins)
    if combo < ns.CASHOUT_MIN_COMBO then return 0 end
    return comboCoins * ns.GetEffect("comboCashout")
end

-------------------------------------------------------------------------------
-- Unlock notifications
-------------------------------------------------------------------------------

-- Fires UPGRADE_UNLOCKED(id) when an upgrade goes from locked to unlocked.
local unlocked = {}

local function CheckUnlocks(announce)
    for _, def in ipairs(ns.UPGRADES) do
        local now = ns.IsUnlocked(def.id)
        if now and not unlocked[def.id] and announce then
            ns.Fire("UPGRADE_UNLOCKED", def.id)
        end
        unlocked[def.id] = now
    end
end

ns.On("LOADED", function() CheckUnlocks(false) end)
ns.On("COINS_CHANGED", function() CheckUnlocks(true) end)
