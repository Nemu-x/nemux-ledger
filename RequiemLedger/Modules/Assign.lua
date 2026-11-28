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
  pi = { key = "pi", spell = 10060, name = "Power Infusion", class = "PRIEST", button = "NemuxPI", macro = "NL PI",
    trigger = { spell = 12042, name = "Arcane Power", secs = 15, class = "MAGE" } },
  inn = { key = "inn", spell = 29166, name = "Innervate", class = "DRUID", button = "NemuxInnervate", macro = "NL Innervate" },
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
  for _, g in ipairs(givers) do
    if g.online then
      if not G.Send(msg, "WHISPER", g.sender) then
        chatWhisper(As.WhisperText(kind, delay), g.sender) -- addon messages blocked (boss fight)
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
    G.Send(msg, IsInRaid() and "RAID" or "PARTY")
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

function As:Alert(kind, who, delay)
  if not frame then buildFrame() end
  local T = RL.Theme
  local k = As.KINDS[kind]
  local row = RL.Guild.byName[who]
  As.alert = { kind = kind, who = who, at = GetTime() + delay, fired = false }
  local icon = Compat.SpellIcon(k.spell)
  if icon then frame.icon.tex:SetTexture(icon) end
  frame.title:SetText(k.name:upper() .. "  >  " .. T.ClassColored(RL.Guild.Short(who), row and row.classFile))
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
    frame.sub:SetText(T.Color("Cast it: /click " .. k.button .. "  ·  right-click to close", "muted"))
    if SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
    if RaidNotice_AddMessage and RaidWarningFrame then
      pcall(RaidNotice_AddMessage, RaidWarningFrame, k.name .. " > " .. RL.Guild.Short(a.who) .. "  NOW",
        ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.3, b = 0.1 })
    end
  end
  if left < -AFTER_NOW then self:Dismiss() end
end

function As:Dismiss()
  As.alert = nil
  if frame then frame:Hide() end
end

-- A request reached me (addon message or whisper). Only from the player I give it to.
function As:OnRequest(who, kind, delay)
  local mine = RL.charDB.assign[kind]
  if not (mine and same(mine, who) and self:CanGive(kind)) then return false end
  local a = As.alert
  if a and a.kind == kind and same(a.who, who) and math.abs(a.at - (GetTime() + delay)) < 2 then return false end -- the same one twice
  self:Alert(kind, who, delay)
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
      end
    end
    RL:Fire("RL_ASSIGN_UPDATED")
    return version
  elseif op == "r" then
    local kind, delay = rest:match("^(%l+)|(%d+)$")
    delay = tonumber(delay)
    if not (kind and As.KINDS[kind] and delay and delay <= MAX_DELAY) then return nil end
    if As:OnRequest(who, kind, delay) and channel == "WHISPER" then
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
function As:OnWhisper(text, sender)
  if not (str(text) and str(sender)) or text:sub(1, 8) ~= "[Nemux] " then return end
  local G = RL.Guild
  local who = G.FullName(sender)
  if not (who and G.byName[who]) then return end
  for kind, k in pairs(As.KINDS) do
    if text:find(k.name .. " please", 1, true) then
      local delay = tonumber(text:match("in (%d+)s$")) or 0
      self:OnRequest(who, kind, math.min(delay, MAX_DELAY))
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
  return target and G.Short(target) or nil -- by name; nil = my current target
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
-- buff on my player; role "get" asks for it.
function As:MacroBody(kind, role)
  local k = As.KINDS[kind]
  if role == "give" then return "#showtooltip " .. self:SpellName(kind) .. "\n/click " .. k.button end
  local tr = k.trigger
  if tr and tr.class == myClass() then
    local tn = Compat.SpellName and Compat.SpellName(tr.spell)
    tn = str(tn) and tn or tr.name
    return "#showtooltip " .. tn .. "\n/cast " .. tn .. "\n/rq " .. kind .. " ap"
  end
  return "#showtooltip\n/rq " .. kind
end

function As:MakeMacro(kind, role)
  if InCombatLockdown() then RL:Print("Macros can't be made in combat."); return false end
  if not (CreateMacro and GetMacroIndexByName) then return false end
  local k = As.KINDS[kind]
  local name = role == "give" and k.macro or ("NL Ask " .. (kind == "pi" and "PI" or k.name))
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
    if self:CanGive(kind) then give[#give + 1] = { role = "give", kind = kind, target = RL.charDB.assign[kind] } end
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
  C_Timer.After(5, function() As:UpdateButtons() end)
end

RL:On("RL_HELLO_SENT", function() C_Timer.After(12, function() As:Share("GUILD") end) end)
RL:On("RL_PEER_HELLO", function(sender) As:Share("WHISPER", sender) end)
RL:On("GROUP_ROSTER_UPDATE", function() As:UpdateButtons() end)
RL:On("PLAYER_REGEN_ENABLED", function() if pending then As:UpdateButtons() end end)
RL:On("CHAT_MSG_WHISPER", function(text, sender) As:OnWhisper(text, sender) end)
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
