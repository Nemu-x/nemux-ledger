-- Assign: who gives which buff to whom (Power Infusion, Innervate), and a
-- signal from the player who gets it: "now", or "in 12 seconds" when their
-- Arcane Power is still running. The giver gets a big alert with a countdown
-- and a sound, and casts with one key: /click NemuxPI (made for them as a macro).
--
-- Messages (B):
--   B|1|<ver>|a|<kind>:<Target>,...   my assignments, to GUILD (and to a guild mate who says hello)
--   B|1|<ver>|r|<kind>|<delay>        "give it to me in <delay> s", WHISPER to the giver (+ group channel)
--   B|1|<ver>|k|<kind>                "got it", WHISPER back
-- The game may block addon messages during boss fights. Then the request goes
-- as a plain whisper ("[Nemux] Power Infusion please now"), which the giver
-- sees in chat and their Nemux Ledger also reads when the game allows it.
-- The asker's macro whispers by itself, twice: see OnWhisper.
-- One message per request: the countdown runs on the giver's side.

local _, RL = ...
local As = RL:NewModule("Assign")
RL.Assign = As

local Compat = RL.Compat
local PROTO = "1"
local MAX_DELAY = 60
local MAX_NAME = 64
local AFTER_NOW = 10 -- the alert stays this long after "now"

As.KINDS = {
  pi = { key = "pi", spell = 10060, name = "Power Infusion", class = "PRIEST", button = "NemuxPI", macro = "NL PI", word = "PI",
    trigger = { spell = 12042, name = "Arcane Power", secs = 15, class = "MAGE" } },
  inn = { key = "inn", spell = 29166, name = "Innervate", class = "DRUID", button = "NemuxInnervate", macro = "NL Innervate", word = "Innervate",
    -- The giver's macro whispers this to the assigned player; their addon shows a toast.
    tell = "Innervate on you!",
    -- Big text on the receiver's screen while the buff is on them.
    popup = "YOU GET INNERVATED",
    -- A second macro for any situation (dungeons, randoms): target or self, told in group chat.
    any = "NL Innervate Any" },
}
As.ORDER = { "pi", "inn" }

local function num(v) return type(v) == "number" and not Compat.IsSecret(v) end
local function str(v) return type(v) == "string" and not Compat.IsSecret(v) end

local function myClass()
  local _, c = UnitClass("player")
  return c
end

local function same(a, b)
  if not (a and b) then return false end
  local G = RL.Guild
  return a == b or G.Short(a) == G.Short(b)
end

-- The raid/party unit of a guild member who is in my group, or nil.
local function groupUnit(name)
  local row = name and RL.Guild.byName[name]
  local guid = row and row.guid
  if not str(guid) then return nil end
  local prefix, n
  if IsInRaid() then prefix, n = "raid", 40 elseif IsInGroup() then prefix, n = "party", 4 else return nil end
  for i = 1, n do
    local g = UnitGUID(prefix .. i)
    if str(g) and g == guid then return prefix .. i, guid end
  end
  return nil
end
As.GroupUnit = groupUnit

-- Battlegrounds and arenas: whispers there come from strangers.
local function inPvP()
  local _, kind = GetInstanceInfo()
  return kind == "pvp" or kind == "arena"
end

function As:CanGive(kind)
  local k = As.KINDS[kind]
  return k ~= nil and k.class == myClass()
end

function As:SpellName(kind)
  local k = As.KINDS[kind]
  local n = Compat.SpellName and Compat.SpellName(k.spell)
  return str(n) and n or k.name
end

-- A guild member by name (any case, with or without surname / realm), or
-- "target" for my current target. Returns the roster name or nil.
function As:FindMember(text)
  local G = RL.Guild
  if type(text) ~= "string" or text == "" then return nil end
  if text:lower() == "target" then
    local guid = UnitGUID("target")
    if not str(guid) then return nil end
    for _, m in ipairs(G.members) do if m.guid == guid then return m.name end end
    return nil
  end
  local want = text:lower()
  for _, m in ipairs(G.members) do
    local s = G.Short(m.name):lower()
    if m.name:lower() == want or s == want or (s:match("^(%S+)") or s) == want then return m.name end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- My assignments (the buffs I give)
-- ---------------------------------------------------------------------------
function As:Message()
  local parts = {}
  for _, kind in ipairs(As.ORDER) do
    local t = RL.charDB.assign[kind]
    if t and self:CanGive(kind) then parts[#parts + 1] = kind .. ":" .. t end
  end
  return table.concat({ "B", PROTO, RL.version, "a", table.concat(parts, ",") }, "|")
end

function As:Share(channel, target)
  if not IsInGuild() then return end
  RL.Guild:Queue(self:Message(), channel or "GUILD", target)
end

-- target = roster name, or nil to clear.
function As:Set(kind, target)
  local k = As.KINDS[kind]
  if not k then return false end
  if not self:CanGive(kind) then
    RL:Print("%s is a %s spell.", k.name, k.class:sub(1, 1) .. k.class:sub(2):lower())
    return false
  end
  if target and (#target > MAX_NAME or target:find("[|,:]")) then return false end
  RL.charDB.assign[kind] = target
  self:UpdateButtons()
  if k.tell then self:RefreshMacro(kind, "give") end -- its whisper names the player
  self:Share("GUILD")
  RL:Fire("RL_ASSIGN_UPDATED")
  if target then
    RL:Print("You give %s to %s. Cast it with the macro (Raids > Assign) or /click %s.", k.name, RL.Guild.Short(target), k.button)
  else
    RL:Print("%s: no one assigned.", k.name)
  end
  return true
end

-- ---------------------------------------------------------------------------
-- Asking for it (the player who gets the buff)
-- ---------------------------------------------------------------------------
-- Guild mates who give me this buff: { { who, sender, online } }
function As:Givers(kind)
  local G = RL.Guild
  local out = {}
  for who, rec in pairs(RL.db.assign) do
    if type(rec) == "table" and type(rec.list) == "table" and rec.list[kind] and G:IsMe(rec.list[kind]) and not G:IsMe(who) then
      local row = G.byName[who]
      out[#out + 1] = { who = who, sender = rec.sender or who, online = row and row.online or false }
    end
  end
  table.sort(out, function(a, b) return a.who < b.who end)
  return out
end

-- Seconds left on my trigger buff (Arcane Power for Power Infusion).
-- justCast: the macro cast it a moment ago; when the game hides auras, trust
-- the spell's normal length.
function As:TriggerLeft(kind, justCast)
  local tr = As.KINDS[kind].trigger
  if not tr then return 0 end
  local buffs = Compat.GetPlayerBuffs()
  if buffs then
    for _, b in ipairs(buffs) do
      if b.spellId == tr.spell or b.name == tr.name then
        if (b.expirationTime or 0) <= 0 then return 0 end
        return math.max(0, math.min(MAX_DELAY, math.floor(b.expirationTime - GetTime() + 0.5)))
      end
    end
  end
  if not justCast then return 0 end
  -- The buff is hidden or not there yet: did the cast go off? Its cooldown just started.
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = pcall(C_Spell.GetSpellCooldown, tr.spell)
    if ok and type(info) == "table" and num(info.startTime) and num(info.duration) then
      local since = GetTime() - info.startTime
      if info.duration > 2 and info.startTime > 0 and since >= 0 and since < 3 then
        return math.max(0, math.floor(tr.secs - since + 0.5))
      end
      return 0 -- not cast (still on cooldown from before, or not known)
    end
  end
  return buffs and 0 or tr.secs
end

local lastAsk = {}

local function chatWhisper(text, target)
  local fn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not fn then return false end
  return pcall(fn, text, "WHISPER", nil, target)
end

function As.WhisperText(kind, delay)
  return string.format("[Nemux] %s please %s", As.KINDS[kind].name, delay > 0 and ("in " .. delay .. "s") or "now")
end

function As:SendRequest(kind, delay)
  local G = RL.Guild
  local givers = self:Givers(kind)
  local msg = table.concat({ "B", PROTO, RL.version, "r", kind, tostring(delay) }, "|")
  local names, viaChat = {}, false
  RL:Debug("PI ask: delay %d, combat %s, chat lockdown %s, givers %d", delay, tostring(InCombatLockdown()),
    tostring(G.Locked and G.Locked()), #givers)
  for _, g in ipairs(givers) do
    RL:Debug("PI ask: giver %s online %s", tostring(g.sender), tostring(g.online))
    if g.online then
      local sent = G.Send(msg, "WHISPER", g.sender)
      RL:Debug("PI ask: addon whisper %s", sent and "sent" or "FAILED")
      if not sent then
        local ok, err = chatWhisper(As.WhisperText(kind, delay), g.sender) -- addon messages blocked (boss fight)
        RL:Debug("PI ask: chat whisper %s %s", ok and "sent" or "FAILED", ok and "" or tostring(err))
        viaChat = true
      end
      names[#names + 1] = G.Short(g.who)
    end
  end
  if #names == 0 then
    RL:Print("Your %s giver is offline.", As.KINDS[kind].name)
    return false
  end
  if IsInGroup() then -- a second way in, in case whispers are slow
    local sent = G.Send(msg, IsInRaid() and "RAID" or "PARTY")
    RL:Debug("PI ask: group copy %s", sent and "sent" or "FAILED")
  else
    RL:Debug("PI ask: not in a group, no group copy")
  end
  RL:Print("Asked %s for %s %s%s.", table.concat(names, ", "), As.KINDS[kind].name,
    delay > 0 and ("in " .. delay .. "s") or "now", viaChat and " (by whisper)" or "")
  return true
end

-- arg: nil = now (or when my Arcane Power ends), "ap" = I just cast it, "12" = in 12 s.
function As:Request(kind, arg)
  local k = As.KINDS[kind]
  if not k then return false end
  if #self:Givers(kind) == 0 then
    RL:Print("No one gives you %s yet. A %s sets it with: /rq assign %s %s",
      k.name, k.class:lower(), kind, RL.Guild.Short(UnitName("player") or "you"))
    return false
  end
  if lastAsk[kind] and GetTime() - lastAsk[kind] < 2 then return false end -- a spammed macro
  lastAsk[kind] = GetTime()
  local n = tonumber(arg)
  if n then return self:SendRequest(kind, math.max(0, math.min(MAX_DELAY, math.floor(n)))) end
  if arg == "ap" or arg == "cast" then
    -- The /cast before it in the macro: the buff lands a moment later.
    C_Timer.After(0.4, function() As:SendRequest(kind, As:TriggerLeft(kind, true)) end)
    return true
  end
  return self:SendRequest(kind, self:TriggerLeft(kind, false))
end

-- ---------------------------------------------------------------------------
-- The alert (the giver's side)
-- ---------------------------------------------------------------------------
As.alert = nil -- { kind, who, at, fired }
local frame

local function savePoint()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  RL.charDB.assignAlert.point = { point, relPoint, x, y }
end

local function buildFrame()
  local T = RL.Theme
  frame = CreateFrame("Frame", "NemuxAssignAlert", UIParent, "BackdropTemplate")
  frame:SetSize(320, 64)
  frame:SetFrameStrata("HIGH")
  T.Panel(frame)
  local p = RL.charDB.assignAlert.point
  if type(p) == "table" and p[1] then
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    frame:SetPoint("TOP", UIParent, "TOP", 0, -170)
  end
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint() end)
  frame:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then As:Dismiss() end end)
  frame.icon = T.Icon(frame, 44)
  frame.icon:SetPoint("LEFT", 10, 0)
  frame.title = T.Text(frame, 16, "silver", T.TITLE_FONT)
  frame.title:SetPoint("TOPLEFT", frame.icon, "TOPRIGHT", 10, -2)
  frame.sub = T.Text(frame, 12, "muted")
  frame.sub:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
  frame.from = T.Text(frame, 16, "silver", T.TITLE_FONT) -- a name the game hides from addons, shown as it is
  frame.from:SetPoint("LEFT", frame.title, "RIGHT", 0, 0)
  frame.count = T.Text(frame, 24, "warn", T.TITLE_FONT)
  frame.count:SetPoint("RIGHT", -14, 0)
  frame:SetScript("OnUpdate", function(self, elapsed)
    self.acc = (self.acc or 0) + elapsed
    if self.acc < 0.1 then return end
    self.acc = 0
    As:Tick()
  end)
  frame:Hide()
end

-- who: a roster name, or nil when the request came as a whisper the game hides
-- (in combat); then hidden is the sender as the game gives it, shown untouched.
-- quiet: "NOW" was already called for this request, only fill in the name.
function As:Alert(kind, who, delay, hidden, quiet)
  if not frame then buildFrame() end
  local T = RL.Theme
  local k = As.KINDS[kind]
  As.alert = { kind = kind, who = who, at = GetTime() + delay, fired = quiet or false, hidden = who == nil }
  local icon = Compat.SpellIcon(k.spell)
  if icon then frame.icon.tex:SetTexture(icon) end
  if who then
    local row = RL.Guild.byName[who]
    frame.title:SetText(k.name:upper() .. "  >  " .. T.ClassColored(RL.Guild.Short(who), row and row.classFile))
    frame.from:SetText("")
  else
    frame.title:SetText(k.name:upper() .. "  >  ")
    if not (hidden and pcall(frame.from.SetText, frame.from, hidden)) then frame.from:SetText("whisper") end
  end
  frame:Show()
  if delay > 0 and SOUNDKIT and SOUNDKIT.TELL_MESSAGE then pcall(PlaySound, SOUNDKIT.TELL_MESSAGE) end
  self:Tick()
end

function As:Tick()
  local a = As.alert
  if not (a and frame) then return end
  local T = RL.Theme
  local k = As.KINDS[a.kind]
  local left = a.at - GetTime()
  if left > 0 then
    frame.count:SetText(T.Color(string.format("%d", math.ceil(left)), "warn"))
    local tr = k.trigger
    frame.sub:SetText(T.Color((tr and (tr.name .. " is up") or "Soon") .. "  ·  get ready", "muted"))
    return
  end
  if not a.fired then
    a.fired = true
    frame.count:SetText(T.Color("NOW", "ok"))
    frame.sub:SetText(T.Color("Cast it: your " .. k.macro .. " macro  ·  right-click to close", "muted"))
    if SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
    RL.Notify.Shout(k.name .. (a.who and (" > " .. RL.Guild.Short(a.who)) or "") .. "  NOW", "bad")
  end
  if left < -AFTER_NOW then self:Dismiss() end
end

function As:Dismiss()
  As.alert = nil
  if frame then frame:Hide() end
end

-- ---------------------------------------------------------------------------
-- The toast (the player who got a buff): "Innervate from Name", a few seconds.
-- ---------------------------------------------------------------------------
-- who: a roster name, or nil when the whisper is hidden (in combat); then
-- hidden is its text as the game gives it, shown untouched.
function As:Toast(kind, who, hidden)
  local T = RL.Theme
  local k = As.KINDS[kind]
  local title
  if who then
    local row = RL.Guild.byName[who]
    title = k.name .. T.Color(" from ", "muted") .. T.ClassColored(RL.Guild.Short(who), row and row.classFile)
  end
  return RL.Notify.Toast({ key = "assign", icon = Compat.SpellIcon(k.spell), title = title or (not hidden and k.name) or nil,
    hidden = hidden, text = who and "Your buff is up." or nil, color = "ok", secs = 4, sound = true })
end

-- The big popup while Innervate is on me. The game hides my buffs from addons in
-- combat, so the GAME shows it: an AuraContainer slot (as in Watch) holding our
-- icon and text. It follows the buff itself, whoever cast it, and not the whisper,
-- which goes out even when the cast fails. Made once, out of combat.
local NO_MANA = { WARRIOR = true, ROGUE = true }
local popups, popupPending = {}, false -- [kind] = the container, or false when the client refused it

local function stylePopup(parent, kind)
  local T = RL.Theme
  local k = As.KINDS[kind]
  parent:SetSize(380, 44)
  local art = parent:CreateTexture(nil, "ARTWORK")
  art:SetSize(40, 40)
  art:SetPoint("LEFT", 0, 0)
  art:SetTexture(Compat.SpellIcon(k.spell))
  art:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local text = T.Text(parent, 26, "ok", T.TITLE_FONT)
  text:SetPoint("LEFT", art, "RIGHT", 12, 0)
  text:SetText(k.popup)
  return art
end

local function popupPlace(f)
  f:ClearAllPoints()
  f:SetPoint("TOP", UIParent, "TOP", 0, -310) -- under the alert and the toasts
end

function As:BuildPopups()
  if NO_MANA[myClass() or ""] then return end
  if InCombatLockdown() then popupPending = true; return end
  popupPending = false
  for _, kind in ipairs(As.ORDER) do
    local k = As.KINDS[kind]
    if k.popup and popups[kind] == nil then
      if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer") end
      local area = CreateFrame("Frame", nil, UIParent)
      area:SetSize(380, 44)
      area:SetFrameStrata("HIGH")
      popupPlace(area)
      local box
      local ok, err = pcall(function()
        box = CreateFrame("AuraContainer", nil, area, "CustomAuraContainerTemplate")
        box:SetAllPoints(area)
        pcall(box.EnableMouse, box, false)
        box:AddAuraSlot("POPUP", "HELPFUL", { -- from anyone, not only |PLAYER
          sortMethod = 0, sortDirection = 0,
          candidateFilters = { includeSpellIDs = { [k.spell] = 1 } },
          initializeFrame = function(button)
            button:EnableMouse(false)
            button:ClearAllPoints()
            button:SetPoint("CENTER", area, "CENTER", 0, 0)
            local art = stylePopup(button, kind)
            pcall(function() -- seconds left, on the icon
              local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
              cd:SetAllPoints(art)
              cd:SetReverse(true)
              cd:SetDrawBling(false)
              cd:SetHideCountdownNumbers(false)
              button:SetDurationCooldown(cd)
            end)
          end,
        })
        box:SetUnit("player")
        box:SetShown(true)
        box:SetEnabled(true)
      end)
      if not ok then
        if box then pcall(box.Hide, box) end
        RL:Debug("popup %s: the client refused it: %s", kind, tostring(err))
      end
      popups[kind] = ok and box or false
    end
  end
end

-- No popup on this client: the giver's whisper shows the text instead.
local function popupFallback(kind)
  if popups[kind] == false then RL.Notify.Shout(As.KINDS[kind].popup, "ok") end
end

-- /rq inn test: what the popup looks like, for 5 seconds.
local preview
function As:TestPopup(kind)
  if not preview then
    preview = CreateFrame("Frame", "NemuxPopupTest", UIParent)
    preview:SetFrameStrata("HIGH")
    stylePopup(preview, kind)
    popupPlace(preview)
  end
  preview:Show()
  C_Timer.After(5, function() preview:Hide() end)
  RL:Print("This is how you see %s on you%s.", As.KINDS[kind].name,
    popups[kind] == false and " (this client can't draw it in combat: you get it from the druid's whisper)" or "")
end

-- Someone now gives me a buff: a card that puts the "ask" macro on my cursor.
function As:OfferMacro(kind, who)
  local k = As.KINDS[kind]
  local row = RL.Guild.byName[who]
  return RL.Notify.Toast({ key = "assignmacro-" .. kind, icon = Compat.SpellIcon(k.spell), color = "ok", secs = 15, sound = true,
    title = RL.Theme.ClassColored(RL.Guild.Short(who), row and row.classFile) .. RL.Theme.Color(" gives you ", "muted") .. k.name,
    text = "Click: get the macro to ask for it.",
    onClick = function() As:MakeMacro(kind, "get") end })
end

-- A request reached me (addon message or whisper). Only from the player I give it to.
function As:OnRequest(who, kind, delay, via)
  RL:Debug("PI got: %s from %s, delay %d, via %s", kind, tostring(who), delay, via or "?")
  local mine = RL.charDB.assign[kind]
  if not (mine and same(mine, who) and self:CanGive(kind)) then
    RL:Debug("PI got: dropped, my %s target is %s", kind, tostring(mine))
    return false
  end
  local a = As.alert
  -- The same request twice (whisper + group copy). One from a hidden whisper is
  -- replaced instead: this one has the name.
  if a and a.kind == kind and not a.hidden and same(a.who, who) and math.abs(a.at - (GetTime() + delay)) < 2 then
    RL:Debug("PI got: duplicate, ignored")
    return false
  end
  -- No trigger to wait out (Innervate): the hidden whisper already called NOW.
  local quiet = a ~= nil and a.kind == kind and a.hidden and a.fired and delay == 0
  self:Alert(kind, who, delay, nil, quiet)
  return true
end

-- ---------------------------------------------------------------------------
-- Messages
-- ---------------------------------------------------------------------------
function As.OnMessage(who, sender, channel, msg)
  local proto, version, op, rest = msg:match("^B|(%d+)|(%d+%.%d+%.%d+)|(%l)|(.*)$")
  if proto ~= PROTO then return nil end
  local G = RL.Guild
  if op == "a" then
    if channel ~= "GUILD" and channel ~= "WHISPER" then return nil end
    local list, n = {}, 0
    for entry in rest:gmatch("[^,]+") do
      local kind, target = entry:match("^(%l+):([^:,|]+)$")
      if not (kind and As.KINDS[kind] and #target <= MAX_NAME) then return nil end
      n = n + 1
      if n > #As.ORDER then return nil end
      list[kind] = target
    end
    local old = RL.db.assign[who]
    RL.db.assign[who] = { at = GetServerTime(), sender = sender, list = list }
    for kind, target in pairs(list) do
      local before = old and type(old.list) == "table" and old.list[kind]
      if G:IsMe(target) and not (before and G:IsMe(before)) then
        local k = As.KINDS[kind]
        RL:Print("%s gives you %s. Ask for it with /rq %s%s, or make a macro in Raids > Assign.", G.Short(who), k.name, kind,
          k.trigger and k.trigger.class == myClass() and (" (or /rq " .. kind .. " ap right after " .. k.trigger.name .. ")") or "")
        As:OfferMacro(kind, who)
      end
    end
    -- My "ask" macro whispers the giver by name: keep it on the right one.
    for _, kind in ipairs(As.ORDER) do
      local before = old and type(old.list) == "table" and old.list[kind]
      local was, is = before and G:IsMe(before) or false, list[kind] and G:IsMe(list[kind]) or false
      if was ~= is then As:RefreshMacro(kind, "get") end
    end
    RL:Fire("RL_ASSIGN_UPDATED")
    return version
  elseif op == "r" then
    local kind, delay = rest:match("^(%l+)|(%d+)$")
    delay = tonumber(delay)
    if not (kind and As.KINDS[kind] and delay and delay <= MAX_DELAY) then return nil end
    if As:OnRequest(who, kind, delay, "addon " .. channel) and channel == "WHISPER" then
      G.Send(table.concat({ "B", PROTO, RL.version, "k", kind }, "|"), "WHISPER", sender)
    end
    return version
  elseif op == "k" then
    local kind = rest:match("^(%l+)$")
    if not (kind and As.KINDS[kind]) or channel ~= "WHISPER" then return nil end
    RL:Print("|cff4fd16e%s got your %s request.|r", G.Short(who), As.KINDS[kind].name)
    return version
  end
  return nil
end

-- The plain whisper fallback: "[Nemux] Power Infusion please in 12s".
-- Which buff I give to someone (at most one per class), or nil.
local function myKind()
  for _, kind in ipairs(As.ORDER) do
    if RL.charDB.assign[kind] and As:CanGive(kind) then return kind end
  end
end

-- Seconds from the request to "now": the asker's macro whispers as it casts
-- their trigger (Arcane Power), so wait it out.
local function waitFor(kind)
  local tr = As.KINDS[kind].trigger
  return tr and tr.secs or 0
end

-- In combat the game hides who whispered and what. Whose whisper could it be?
-- true = surely them, false = surely not, nil = can't tell (counted as theirs).
-- The GUID (the event's 12th value) may still be readable when the name is not.
local function maybeFrom(name, sender, guid)
  if str(sender) then return same(RL.Guild.FullName(sender) or sender, name) end
  local row = RL.Guild.byName[name]
  if str(guid) and row and str(row.guid) then return guid == row.guid end
  return nil
end

-- A hidden whisper says only that it came, and when. So the asker's macro sends
-- two in one press: a pair this close together is a request, a single one is
-- just someone writing to me.
local PAIR_SECS = 0.5
local lastHidden

function As:OnWhisper(text, sender, guid)
  if not (str(text) and str(sender)) then
    -- A request also needs the player I give it to in my group, no
    -- battleground, and no sign that the whisper is from someone else.
    local kind = myKind()
    RL:Debug("PI whisper: hidden by the game (text secret %s, sender secret %s, guid secret %s), giving %s, in group %s",
      tostring(Compat.IsSecret(text)), tostring(Compat.IsSecret(sender)), tostring(Compat.IsSecret(guid)),
      tostring(kind), tostring(IsInGroup()))
    if not IsInGroup() or inPvP() then return end
    if not kind then
      -- Someone gives me a buff that comes with a whisper (Innervate): show it
      -- only if it is surely them. Otherwise the popup on the buff itself will do.
      for _, kk in ipairs(As.ORDER) do
        if As.KINDS[kk].tell then
          for _, g in ipairs(self:Givers(kk)) do
            if groupUnit(g.who) and maybeFrom(g.who, sender, guid) then
              self:Toast(kk, nil, text)
              popupFallback(kk)
              return
            end
          end
        end
      end
      return
    end
    local mine = RL.charDB.assign[kind]
    if not groupUnit(mine) then RL:Debug("PI whisper: %s is not in my group, ignored", tostring(mine)); return end
    if maybeFrom(mine, sender, guid) == false then RL:Debug("PI whisper: not from %s, ignored", tostring(mine)); return end
    local now = GetTime()
    local paired = lastHidden and now - lastHidden <= PAIR_SECS
    lastHidden = not paired and now or nil
    if not paired then RL:Debug("PI whisper: a single one, not a request (yet)"); return end
    local a = As.alert
    -- One is already counting down; with nothing to wait out (Innervate) it says
    -- NOW at once, and the same request may come twice (whisper + addon message).
    if a and a.kind == kind and (not a.fired or waitFor(kind) == 0) then return end
    self:Alert(kind, nil, waitFor(kind), sender)
    return
  end
  local G = RL.Guild
  local who = G.FullName(sender)
  if not (who and G.byName[who]) then
    if text:sub(1, 8) == "[Nemux] " then RL:Debug("PI whisper: %s is not in my guild roster", tostring(who)) end
    return
  end
  local plain = text:match("^%s*(.-)%s*$")
  -- The giver's macro: "Innervate on you!"
  for _, kk in ipairs(As.ORDER) do
    local tell = As.KINDS[kk].tell
    if tell and plain:lower() == tell:lower() then self:Toast(kk, who); popupFallback(kk); return end
  end
  -- The asker's macro: just the word ("PI"), whispered as they cast their trigger.
  local kind = myKind()
  if kind and plain:lower() == As.KINDS[kind].word:lower() then
    self:OnRequest(who, kind, waitFor(kind), "macro whisper")
    return
  end
  if text:sub(1, 8) ~= "[Nemux] " then return end
  for kind, k in pairs(As.KINDS) do
    if text:find(k.name .. " please", 1, true) then
      local delay = tonumber(text:match("in (%d+)s$")) or 0
      self:OnRequest(who, kind, math.min(delay, MAX_DELAY), "chat whisper")
      return
    end
  end
end

-- ---------------------------------------------------------------------------
-- Casting with one key: a hidden secure button per buff, aimed at my
-- assigned player. It can only be re-aimed out of combat.
-- ---------------------------------------------------------------------------
local buttons, pending = {}, false

local function unitFor(target)
  local G = RL.Guild
  local row = target and G.byName[target]
  local guid = row and row.guid
  if guid then
    local prefix, n = nil, 0
    if IsInRaid() then prefix, n = "raid", 40 elseif IsInGroup() then prefix, n = "party", 4 end
    for i = 1, n do
      local g = UnitGUID(prefix .. i)
      if str(g) and g == guid then return prefix .. i end
    end
  end
  -- By name; the game knows players by their first name only ("Ky", not "Ky Le").
  -- nil = my current target.
  if not target then return nil end
  local s = G.Short(target)
  return s:match("^(%S+)") or s
end

function As:UpdateButtons()
  if InCombatLockdown() then pending = true; return end
  pending = false
  for _, kind in ipairs(As.ORDER) do
    local k = As.KINDS[kind]
    if self:CanGive(kind) then
      local b = buttons[kind]
      if not b then
        b = CreateFrame("Button", k.button, UIParent, "SecureActionButtonTemplate")
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:SetAttribute("type", "spell")
        buttons[kind] = b
      end
      b:SetAttribute("spell", self:SpellName(kind))
      b:SetAttribute("unit", unitFor(RL.charDB.assign[kind]))
      b.unit = unitFor(RL.charDB.assign[kind])
    end
  end
end

-- A macro on the cursor, ready to drop on an action bar. role "give" casts the
-- buff on my player; "any" casts it on my target (or me) and says so in group
-- chat; "get" asks for it.
function As:MacroBody(kind, role)
  local k = As.KINDS[kind]
  local sn = self:SpellName(kind)
  if role == "give" then
    -- The secure button acts only on the press that matches "cast on key down"
    -- (ActionButtonUseKeyDown); a bare /click is a key-up and is ignored when
    -- that setting is on. One line for each: only the matching one casts.
    local body = "#showtooltip " .. sn .. "\n/click " .. k.button .. " LeftButton 1\n/click " .. k.button
    local t = RL.charDB.assign[kind]
    if k.tell and t then body = body .. "\n/w " .. RL.Guild.Short(t) .. " " .. k.tell end
    return body
  end
  if role == "any" then
    -- %t is my target's first name, enough to read in chat; a whisper would need the surname.
    return "#showtooltip " .. sn .. "\n/cast [help,nodead][@player] " .. sn
      .. "\n/" .. (IsInRaid() and "raid" or "p") .. " " .. k.name .. " on %t"
  end
  -- The /w line runs from the player's own key press, so the game lets it out
  -- in combat (an addon's whisper is blocked there). Full name: Forever names
  -- have a surname.
  local giver = self:Givers(kind)[1]
  -- Two whispers: in combat the giver's addon can't read them, the pair is the sign.
  local to = giver and ("\n/w " .. RL.Guild.Short(giver.who) .. " ")
  local w = to and (to .. k.word .. to .. k.name .. " please") or ""
  local tr = k.trigger
  if tr and tr.class == myClass() then
    local tn = Compat.SpellName and Compat.SpellName(tr.spell)
    tn = str(tn) and tn or tr.name
    return "#showtooltip " .. tn .. "\n/cast " .. tn .. w .. "\n/rq " .. kind .. " ap"
  end
  return "#showtooltip" .. w .. "\n/rq " .. kind
end

local function macroName(kind, role)
  local k = As.KINDS[kind]
  if role == "give" then return k.macro end
  if role == "any" then return k.any end
  return "NL Ask " .. (kind == "pi" and "PI" or k.name)
end

-- Rewrite a macro I already have (its whisper names the other player).
-- Macros can't change in combat: then it waits for the end of the fight.
local stale = {}
function As:RefreshMacro(kind, role)
  if not (GetMacroIndexByName and EditMacro) then return end
  if InCombatLockdown() then stale[role .. ":" .. kind] = { kind, role }; return end
  local name = macroName(kind, role)
  local ok, idx = pcall(GetMacroIndexByName, name)
  if ok and type(idx) == "number" and idx > 0 then pcall(EditMacro, idx, name, nil, self:MacroBody(kind, role)) end
end

function As:MakeMacro(kind, role)
  if InCombatLockdown() then RL:Print("Macros can't be made in combat."); return false end
  if not (CreateMacro and GetMacroIndexByName) then return false end
  local name = macroName(kind, role)
  local body = self:MacroBody(kind, role)
  local ok, idx = pcall(GetMacroIndexByName, name)
  if ok and type(idx) == "number" and idx > 0 then
    pcall(EditMacro, idx, name, nil, body)
  else
    ok, idx = pcall(CreateMacro, name, "INV_MISC_QUESTIONMARK", body, true)
    if not ok or type(idx) ~= "number" then
      RL:Print("The game would not make the macro (macro slots full?). Make it by hand: %s", body:gsub("\n", " ; "))
      return false
    end
  end
  if PickupMacro then pcall(PickupMacro, idx) end
  RL:Print("Macro \"%s\" is on your cursor: drop it on an action bar. It is also in /macro (character tab).", name)
  return true
end

-- ---------------------------------------------------------------------------
-- Rows for the UI (Raids > Assign)
--   { section } | { role = "give" | "get" | "guild", kind, giver, target, online }
-- ---------------------------------------------------------------------------
function As:Rows()
  local G = RL.Guild
  local out, get, guild = {}, {}, {}
  local give = {}
  for _, kind in ipairs(As.ORDER) do
    if self:CanGive(kind) then
      give[#give + 1] = { role = "give", kind = kind, target = RL.charDB.assign[kind] }
      if As.KINDS[kind].any then give[#give + 1] = { role = "any", kind = kind } end
    end
  end
  for who, rec in pairs(RL.db.assign) do
    if type(rec) == "table" and type(rec.list) == "table" and not G:IsMe(who) then
      for kind, target in pairs(rec.list) do
        if As.KINDS[kind] then
          local row = G.byName[who]
          local e = { kind = kind, giver = who, target = target, online = row and row.online or false, classFile = row and row.classFile }
          if G:IsMe(target) then e.role = "get"; get[#get + 1] = e else e.role = "guild"; guild[#guild + 1] = e end
        end
      end
    end
  end
  local function byKind(a, b)
    if a.kind ~= b.kind then return a.kind > b.kind end -- pi before inn
    return (a.giver or "") < (b.giver or "")
  end
  table.sort(get, byKind)
  table.sort(guild, byKind)
  local function add(title, list)
    if #list == 0 then return end
    out[#out + 1] = { section = title }
    for _, e in ipairs(list) do out[#out + 1] = e end
  end
  add("YOU GIVE", give)
  add("FOR YOU", get)
  add("GUILD", guild)
  return out
end

function As:Prune()
  local G = RL.Guild
  if not IsInGuild() or G.total == 0 then return end
  for who in pairs(RL.db.assign) do
    if not G.byName[who] then RL.db.assign[who] = nil end
  end
end

-- ---------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------
function As:Init()
  RL.Guild.handlers.B = As.OnMessage
  RL.Guild.groupKinds.B = true
end

function As:OnLogin()
  C_Timer.After(5, function() 
    As:UpdateButtons()
    As:BuildPopups()
    -- Macros made by an older version whisper once: bring them up to date.
    for _, kind in ipairs(As.ORDER) do
      if #As:Givers(kind) > 0 then As:RefreshMacro(kind, "get") end
    end
  end)
end

RL:On("RL_HELLO_SENT", function() C_Timer.After(12, function() As:Share("GUILD") end) end)
RL:On("RL_PEER_HELLO", function(sender) As:Share("WHISPER", sender) end)
RL:On("GROUP_ROSTER_UPDATE", function() As:UpdateButtons() end)
RL:On("PLAYER_REGEN_ENABLED", function()
  if pending then As:UpdateButtons() end
  if popupPending then As:BuildPopups() end
  if next(stale) then
    local list = stale
    stale = {}
    for _, e in pairs(list) do As:RefreshMacro(e[1], e[2]) end
  end
end)
RL:On("CHAT_MSG_WHISPER", function(text, sender, ...) As:OnWhisper(text, sender, (select(10, ...))) end)
RL:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  local a = As.alert
  if unit == "player" and a and num(spellID) and spellID == As.KINDS[a.kind].spell then As:Dismiss() end
end)
local pruned = false
RL:On("RL_GUILD_UPDATED", function()
  if not pruned and RL.Guild.total > 0 then
    pruned = true
    As:Prune()
    As:UpdateButtons() -- the roster now has GUIDs for the target lookup
  end
end)
