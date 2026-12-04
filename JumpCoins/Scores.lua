-- Scores: shares lifetime coins with Battle.net friends and the guild, and
-- passes along scores heard from others so they spread between players.
--
-- Scores are stored account-wide in JumpCoinsScoresDB. Anyone can fake a score
-- by editing their save, so this is for comparing with friends.

local _, ns = ...

local PREFIX = "JumpCoins"
local PROTOCOL = "1"              -- bump when the message format changes
local GUILD_LIMIT = 255           -- longest message each channel allows, in bytes
local FRIEND_LIMIT = 4000
local RELAY_MAX = 25              -- other players' scores passed along per sync
local MAX_SCORES = 200            -- other players' scores kept
local EXPIRE_SECONDS = 30 * 86400 -- forget players not heard from in this long
local CLOCK_SLACK = 3600          -- reject scores dated further ahead than this
local FIRST_SYNC = 15             -- seconds after login
local SYNC_SECONDS = 600
local REPLY_SECONDS = 60          -- answer each friend at most this often
local SEND_SECONDS = 1.2          -- gap between messages, to stay under WoW's limit

local store
local fakeScores = {} -- from /jc debug scores; never saved or shared

local function PlayerKey()
    local realm = GetNormalizedRealmName()
    local name = UnitName("player")
    return name and realm and (name .. "-" .. realm)
end

-------------------------------------------------------------------------------
-- Scores
-------------------------------------------------------------------------------

local function IsExpired(score)
    return GetServerTime() - score.at > EXPIRE_SECONDS
end

-- Best first. Ties go alphabetically so the order is stable.
local function ByCoins(a, b)
    if a.coins ~= b.coins then return a.coins > b.coins end
    return a.key < b.key
end

local function OthersByCoins()
    local list = {}
    for key, score in pairs(store.scores) do
        if not score.mine then
            table.insert(list, { key = key, coins = score.coins, at = score.at })
        end
    end
    table.sort(list, ByCoins)
    return list
end

local function Prune()
    for key, score in pairs(store.scores) do
        if not score.mine and IsExpired(score) then store.scores[key] = nil end
    end
    local others = OthersByCoins()
    for i = MAX_SCORES + 1, #others do store.scores[others[i].key] = nil end
end

function ns.IsUnranked()
    local key = PlayerKey()
    return key ~= nil and store.unranked[key] == true
end

-- Unranked characters share a score of 0, which takes them off friends' boards.
local function UpdateOwnScore()
    local key = PlayerKey()
    if not key then return end
    local coins = store.unranked[key] and 0 or math.floor(ns.db.lifetimeCoins)
    store.scores[key] = { coins = coins, at = GetServerTime(), mine = true }
end

-- Everyone with coins, best first: { key, coins, mine, isPlayer }.
function ns.GetRanking()
    UpdateOwnScore()
    local list, playerKey = {}, PlayerKey()
    for key, score in pairs(store.scores) do
        if score.coins > 0 and (score.mine or not IsExpired(score)) then
            table.insert(list, { key = key, coins = score.coins, mine = score.mine, isPlayer = key == playerKey })
        end
    end
    for key, coins in pairs(fakeScores) do
        table.insert(list, { key = key, coins = coins })
    end
    table.sort(list, ByCoins)
    return list
end

-------------------------------------------------------------------------------
-- Messages: "1;Name-Realm,coins,time;Name-Realm,coins,time". A "?" after the
-- version asks a friend to send their scores back.
-------------------------------------------------------------------------------

function ns.PackScores(scores, limit, ask)
    local header = PROTOCOL .. (ask and "?" or "")
    local messages, current = {}, header
    for _, score in ipairs(scores) do
        local entry = string.format(";%s,%.0f,%d", score.key, score.coins, score.at)
        if #current + #entry > limit then
            table.insert(messages, current)
            current = PROTOCOL
        end
        current = current .. entry
    end
    table.insert(messages, current)
    return messages
end

-- Saves any newer scores in a message. Returns true if the sender wants a reply.
function ns.ReceiveScores(text)
    local version, ask, body = text:match("^(%d+)(%??)(.*)$")
    if version ~= PROTOCOL then return false end

    local changed = false
    local latest = GetServerTime() + CLOCK_SLACK
    for key, coins, at in body:gmatch(";([^,;|%c]+%-[^,;|%c]+),(%d+),(%d+)") do
        coins, at = tonumber(coins), tonumber(at)
        local known = store.scores[key]
        local valid = #key <= 64 and coins < 1e24 and at <= latest and not IsExpired({ at = at })
        -- Only this account's own game decides its characters' scores.
        if valid and (not known or (not known.mine and at > known.at)) then
            store.scores[key] = { coins = coins, at = at }
            changed = true
        end
    end
    if changed then
        Prune()
        ns.Fire("SCORES_CHANGED")
    end
    return ask == "?"
end

-- This account's characters, then the best of everyone else.
local function ScoresToShare()
    UpdateOwnScore()
    local list = {}
    for key, score in pairs(store.scores) do
        if score.mine and not IsExpired(score) then
            table.insert(list, { key = key, coins = score.coins, at = score.at })
        end
    end
    table.sort(list, ByCoins)
    local others = OthersByCoins()
    for i = 1, math.min(RELAY_MAX, #others) do
        if not IsExpired(others[i]) then table.insert(list, others[i]) end
    end
    return list
end

-------------------------------------------------------------------------------
-- Sending
-------------------------------------------------------------------------------

local queue, sending = {}, false

-- Some clients block addon messages during boss fights and similar.
local function IsLockedDown()
    return C_ChatInfo.InChatMessagingLockdown ~= nil and C_ChatInfo.InChatMessagingLockdown()
end

local function SendNext()
    local send = table.remove(queue, 1)
    if not send then
        sending = false
        return
    end
    if store.share and not IsLockedDown() then send() end
    C_Timer.After(SEND_SECONDS, SendNext)
end

local function Enqueue(send)
    table.insert(queue, send)
    if not sending then
        sending = true
        SendNext()
    end
end

local function SendToFriend(gameAccountID, scores, ask)
    for _, message in ipairs(ns.PackScores(scores, FRIEND_LIMIT, ask)) do
        Enqueue(function() C_BattleNet.SendGameData(gameAccountID, PREFIX, message) end)
    end
end

-- Online Battle.net friends playing this version of WoW.
local function OnlineFriends()
    local ids = {}
    if not (C_BattleNet and C_BattleNet.SendGameData and BNGetNumFriends) then return ids end
    local total = BNGetNumFriends() or 0
    for i = 1, total do
        for j = 1, C_BattleNet.GetFriendNumGameAccounts(i) do
            local game = C_BattleNet.GetFriendGameAccountInfo(i, j)
            if game and game.isOnline and game.clientProgram == "WoW" and game.wowProjectID == WOW_PROJECT_ID then
                table.insert(ids, game.gameAccountID)
            end
        end
    end
    return ids
end

-- Returns how many friends it's sending to, and whether it's sending to a guild.
function ns.SyncScores(ask)
    if not store.share or IsLockedDown() or #queue > 0 then return 0, false end
    local scores = ScoresToShare()
    local friends, inGuild = OnlineFriends(), IsInGuild() and true or false
    for _, id in ipairs(friends) do SendToFriend(id, scores, ask) end
    if inGuild then
        for _, message in ipairs(ns.PackScores(scores, GUILD_LIMIT)) do
            Enqueue(function() C_ChatInfo.SendAddonMessage(PREFIX, message, "GUILD") end)
        end
    end
    return #friends, inGuild
end

function ns.IsSharingScores()
    return store.share
end

function ns.SetSharingScores(share)
    store.share = share
    ns.Fire("SCORES_CHANGED")
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local lastReply = {}

local function OnMessage(event, prefix, text, _, sender)
    -- Newer clients hide message contents from addons at times.
    if issecretvalue and (issecretvalue(prefix) or issecretvalue(text)) then return end
    if prefix ~= PREFIX then return end
    local wantsReply = ns.ReceiveScores(text)
    if wantsReply and event == "BN_CHAT_MSG_ADDON" and store.share then
        local now = GetTime()
        if not lastReply[sender] or now - lastReply[sender] >= REPLY_SECONDS then
            lastReply[sender] = now
            SendToFriend(sender, ScoresToShare())
        end
    end
end

local function SyncLoop()
    ns.SyncScores()
    C_Timer.After(SYNC_SECONDS, SyncLoop)
end

ns.On("LOADED", function()
    JumpCoinsScoresDB = JumpCoinsScoresDB or {}
    store = JumpCoinsScoresDB
    store.version = store.version or 1
    store.scores = store.scores or {}
    store.unranked = store.unranked or {}
    if store.share == nil then store.share = true end
    Prune()

    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("CHAT_MSG_ADDON")
    f:RegisterEvent("BN_CHAT_MSG_ADDON")
    f:SetScript("OnEvent", function(self, event, ...)
        if event == "PLAYER_ENTERING_WORLD" then
            self:UnregisterEvent("PLAYER_ENTERING_WORLD")
            C_Timer.After(FIRST_SYNC, function()
                ns.SyncScores(true)
                C_Timer.After(SYNC_SECONDS, SyncLoop)
            end)
        else
            OnMessage(event, ...)
        end
    end)
    ns.scoreEvents = f
end)

-- Debug commands change progress, so that character is unranked until a reset.
ns.On("DEBUG_PROGRESS", function()
    local key = PlayerKey()
    if not key or store.unranked[key] then return end
    store.unranked[key] = true
    ns.Print("Debug commands take this character off the leaderboard until you reset its progress.")
    ns.Fire("SCORES_CHANGED")
end)

ns.On("PROGRESS_RESET", function()
    local key = PlayerKey()
    if key then store.unranked[key] = nil end
    ns.Fire("SCORES_CHANGED")
end)

-- Sample rivals for checking the window without other players.
function ns.AddFakeScores()
    for i = 1, 12 do
        fakeScores["Rival" .. i .. "-Testrealm"] = math.floor(50 * 3 ^ i)
    end
    ns.Fire("SCORES_CHANGED")
end
