-- Leaderboard: window ranking players by lifetime coins (data from Scores.lua).

local _, ns = ...

local WIDTH = 300
local ROWS = 10
local ROW_HEIGHT = 20
local HEADER = 58
local FOOTER = 64

local board

-- Hides the realm for players on the same realm as you.
local function DisplayName(key)
    local name, realm = key:match("^(.-)%-(.+)$")
    if realm == GetNormalizedRealmName() then return name end
    return key
end

local function SetRow(row, rank, entry)
    if not entry then
        row.name:SetText("")
        row.coins:SetText("")
        return
    end
    local color = entry.isPlayer and "|cff40ff40" or "|cffffffff"
    row.name:SetText(string.format("%s%d. %s|r", color, rank, DisplayName(entry.key)))
    row.coins:SetText("|cffffd100" .. ns.FormatNumber(entry.coins) .. "|r")
end

local function StatusText(ranking, playerRank)
    if ns.IsUnranked() then
        return "Not ranked: this character used debug commands."
    elseif not playerRank then
        return "Jump to get on the board!"
    elseif playerRank > ROWS then
        return string.format("You're #%d with %s.", playerRank, ns.FormatNumber(ranking[playerRank].coins))
    elseif #ranking == 1 then
        return "Friends and guildmates with the addon appear here."
    end
    return string.format("You're #%d of %d.", playerRank, #ranking)
end

local function Refresh()
    if not board or not board:IsShown() then return end
    local ranking = ns.GetRanking()
    local playerRank
    for rank, entry in ipairs(ranking) do
        if entry.isPlayer then playerRank = rank end
    end
    for i, row in ipairs(board.rows) do
        SetRow(row, i, ranking[i])
    end
    board.status:SetText(StatusText(ranking, playerRank))
    board.share:SetText(ns.IsSharingScores() and "Sharing: On" or "Sharing: Off")
end

local function CreateRow(parent, index)
    local row = {}
    local y = -HEADER - (index - 1) * ROW_HEIGHT
    row.coins = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.coins:SetPoint("TOPRIGHT", -16, y)
    row.name = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", 16, y)
    row.name:SetPoint("RIGHT", row.coins, "LEFT", -8, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    return row
end

local function CreateBoard()
    local f = CreateFrame("Frame", "JumpCoinsLeaderboard", UIParent, ns.BACKDROP_TEMPLATE)
    f:SetSize(WIDTH, HEADER + ROWS * ROW_HEIGHT + FOOTER)
    f:SetPoint("CENTER", 345, 0) -- beside the shop
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    ns.ApplyBackdrop(f, 0.9)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 14, -12)
    f.title:SetText("Leaderboard")

    f.subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.subtitle:SetPoint("TOPLEFT", 16, -34)
    f.subtitle:SetText("Coins earned in total")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    f.rows = {}
    for i = 1, ROWS do f.rows[i] = CreateRow(f, i) end

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("BOTTOMLEFT", 16, 40)

    f.share = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.share:SetSize(110, 22)
    f.share:SetPoint("BOTTOMLEFT", 12, 10)
    f.share:SetScript("OnClick", function() ns.SetSharingScores(not ns.IsSharingScores()) end)
    f.share:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Score sharing")
        GameTooltip:AddLine("Sends your characters' names and total coins to Battle.net friends and your guild. "
            .. "Their addons pass scores on to their own friends and guilds.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.share:SetScript("OnLeave", GameTooltip_Hide)

    f:SetScript("OnShow", Refresh)
    f:Hide()
    table.insert(UISpecialFrames, "JumpCoinsLeaderboard")
    return f
end

function ns.ToggleLeaderboard()
    board = board or CreateBoard()
    board:SetShown(not board:IsShown())
end

ns.On("SCORES_CHANGED", Refresh)
ns.On("COINS_CHANGED", Refresh)
