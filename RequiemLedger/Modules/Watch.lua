-- Watch: icons for the spells you pick. An icon glows when its spell is ready to cast, and the spell's
-- buttons on the default action bars can glow too. Any spell works; each class has built-in suggestions,
-- all off until you tick them. Settings: /rq watch.
--
-- Ready = usable (enough mana) and off cooldown, or on the GCD only. On WoW: Forever,
-- C_Spell.GetSpellCooldown's isActive / isOnGCD and C_Spell.IsSpellUsable stay readable in combat.
-- The cooldown sweep takes Blizzard's DurationObject as is: its numbers are secret in combat.
--
-- "Out" (on for Prayer of Mending): your buff from the spell on anyone in the group can't be read in combat,
-- so Blizzard AuraContainers draw it over the icon. That hides the glow while one is out and shows who has it.
--
-- The ready rule, the glows and the covers follow PoM Ready 1.1.2 by Emet (MIT licence).

local _, RL = ...
local W = RL:NewModule("Watch")
RL.Watch = W

local Compat = RL.Compat
local secret = Compat.IsSecret

local ON_DELAY = 0.3 -- s a "ready" reading must last before the glow comes on
local GRACE = 1.5    -- s a "not ready" reading must last before it dims (a wand shot blips the cooldown)
local TICK = 0.1
local MAX_PAD = 11   -- px the biggest glow reaches past an icon
local BAR_PAD = 4    -- px of the ring inside an action button's edges
local QUESTION = 134400
local SPACING = 6

local function num(v) return type(v) == "number" and not secret(v) end
local function str(v) return type(v) == "string" and not secret(v) end

-- ---------------------------------------------------------------------------
-- Built-in suggestions per class. All off until ticked. Names come from the game, in its language.
--   ranks: other IDs of the same spell, low to high. auras: the buff IDs it puts on its target.
--   cover: "Out" on by default. scan: ID ranges to search for more buff IDs with the spell's name.
-- ---------------------------------------------------------------------------
W.PRESETS = {
  PRIEST = {
    { id = 401859, ranks = { 1240826, 1240827 }, auras = { 401877 }, cover = true,
      scan = { { 401800, 402000 }, { 1240000, 1242000 } } }, -- Prayer of Mending
    { id = 10060 }, -- Power Infusion
    { id = 14751 }, -- Inner Focus
    { id = 6346 },  -- Fear Ward
    { id = 13908 }, -- Desperate Prayer
    { id = 8122 },  -- Psychic Scream
    { id = 586 },   -- Fade
  },
  DRUID = {
    { id = 29166 }, -- Innervate
    { id = 20484 }, -- Rebirth
    { id = 17116 }, -- Nature's Swiftness
    { id = 18562 }, -- Swiftmend
    { id = 22812 }, -- Barkskin
    { id = 740 },   -- Tranquility
  },
  MAGE = {
    { id = 12051 }, -- Evocation
    { id = 12042 }, -- Arcane Power
    { id = 12043 }, -- Presence of Mind
    { id = 11129 }, -- Combustion
    { id = 12472 }, -- Cold Snap
    { id = 11958 }, -- Ice Block
    { id = 2139 },  -- Counterspell
    { id = 1953 },  -- Blink
  },
  PALADIN = {
    { id = 633 },   -- Lay on Hands
    { id = 642 },   -- Divine Shield
    { id = 1022 },  -- Blessing of Protection
    { id = 19752 }, -- Divine Intervention
    { id = 20216 }, -- Divine Favor
    { id = 20473 }, -- Holy Shock
    { id = 853 },   -- Hammer of Justice
  },
  SHAMAN = {
    { id = 16188 }, -- Nature's Swiftness
    { id = 16190 }, -- Mana Tide Totem
    { id = 16166 }, -- Elemental Mastery
    { id = 8042 },  -- Earth Shock
    { id = 8177 },  -- Grounding Totem
  },
  WARRIOR = {
    { id = 871 },   -- Shield Wall
    { id = 12975 }, -- Last Stand
    { id = 1719 },  -- Recklessness
    { id = 20230 }, -- Retaliation
    { id = 12292 }, -- Death Wish
    { id = 2687 },  -- Bloodrage
    { id = 7384 },  -- Overpower (usable after a dodge)
    { id = 6572 },  -- Revenge (usable after a block, dodge or parry)
    { id = 355 },   -- Taunt
    { id = 6552 },  -- Pummel
  },
  ROGUE = {
    { id = 1856 },  -- Vanish
    { id = 5277 },  -- Evasion
    { id = 2983 },  -- Sprint
    { id = 13750 }, -- Adrenaline Rush
    { id = 13877 }, -- Blade Flurry
    { id = 14177 }, -- Cold Blood
    { id = 14185 }, -- Preparation
    { id = 2094 },  -- Blind
    { id = 1766 },  -- Kick
    { id = 14251 }, -- Riposte (usable after a parry)
  },
  HUNTER = {
    { id = 3045 },  -- Rapid Fire
    { id = 19574 }, -- Bestial Wrath
    { id = 19434 }, -- Aimed Shot
    { id = 2643 },  -- Multi-Shot
    { id = 5384 },  -- Feign Death
    { id = 1499 },  -- Freezing Trap
    { id = 19263 }, -- Deterrence
    { id = 19801 }, -- Tranquilizing Shot
    { id = 19306 }, -- Counterattack (usable after a parry)
    { id = 1495 },  -- Mongoose Bite (usable after a dodge)
  },
  WARLOCK = {
    { id = 6789 },  -- Death Coil
    { id = 5484 },  -- Howl of Terror
    { id = 18708 }, -- Fel Domination
    { id = 18288 }, -- Amplify Curse
    { id = 17877 }, -- Shadowburn
    { id = 17962 }, -- Conflagrate
    { id = 1293695 }, -- Demonic Brand (Forever)
  },
}

W.GLOWS = { "proc", "ring", "flash", "sparkles", "none" }
W.GLOW_LABEL = { proc = "Proc glow", ring = "Gold ring", flash = "Flash", sparkles = "Sparkles", none = "No glow" }
W.SHOW = { "always", "group", "combat" }
W.SHOW_LABEL = { always = "Always", group = "In a group", combat = "In combat" }

-- ---------------------------------------------------------------------------
-- Ready logic (pure, tested offline)
-- ---------------------------------------------------------------------------

-- cd: C_Spell.GetSpellCooldown()'s table. Anything unreadable counts as not ready.
function W.IsReady(cd, usable)
  if secret(cd) or type(cd) ~= "table" or secret(usable) or usable ~= true then return false end
  local active, onGCD = cd.isActive, cd.isOnGCD
  if active ~= nil or onGCD ~= nil then
    if secret(active) or secret(onGCD) then return false end
    return active == false or onGCD == true
  end
  -- A client without isActive: plain numbers only. 1.5 s or less is the GCD.
  local start, dur = cd.startTime, cd.duration
  if not (num(start) and num(dur)) then return false end
  return start <= 0 or dur <= 1.5 or start + dur <= GetTime()
end

-- Whether the glow shows, given whether it shows now and how long the spell has read ready / not ready in a row.
function W.ShowReady(shown, readyFor, notReadyFor)
  if shown then return notReadyFor < GRACE end
  return readyFor >= ON_DELAY
end

-- mode: "always" | "group" | "combat". An unreadable "grouped" counts as grouped.
function W.Allowed(mode, grouped, combat)
  if mode == "group" then return secret(grouped) or grouped ~= false end
  if mode == "combat" then return combat == true end
  return true
end

-- ---------------------------------------------------------------------------
-- Spells
-- ---------------------------------------------------------------------------
local function spellName(id)
  if not (C_Spell and C_Spell.GetSpellName) then return nil end
  local ok, n = pcall(C_Spell.GetSpellName, id)
  if ok and str(n) and n ~= "" then return n end
end

local function spellIcon(id)
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, id)
    if ok and t and not secret(t) then return t end
  end
  return QUESTION
end

local function known(id)
  if not IsPlayerSpell then return false end
  local ok, k = pcall(IsPlayerSpell, id)
  return ok and not secret(k) and k == true
end

-- The spell's ID the player has, by name first (the game answers with the rank in the spellbook).
local function nameInfoID(name)
  if not (name and C_Spell and C_Spell.GetSpellInfo) then return nil end
  local ok, info = pcall(C_Spell.GetSpellInfo, name)
  if ok and type(info) == "table" and not secret(info) and num(info.spellID) then return info.spellID end
end

-- Spell from a name, an ID or a spell link. Returns its ID or nil.
function W:Find(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil end
  local id = tonumber(text:match("[Ss]pell:(%d+)") or text:match("^(%d+)$"))
  if id then return spellName(id) and id or nil end
  local name = text:match("%[(.-)%]") or text
  return nameInfoID(name)
end

local function db() return RL.charDB.watch end

local function presetFor(id)
  for _, p in ipairs(W.PRESETS[W.class or ""] or {}) do
    if p.id == id then return p end
  end
end

-- Saved settings for one spell, made on first use.
function W:Settings(id)
  local all = db().spells
  local s = all[id]
  if type(s) ~= "table" then
    local p = presetFor(id)
    s = { on = false, icon = true, glow = "proc", bars = true, sound = false, text = false, cover = p and p.cover or false }
    all[id] = s
  end
  -- Test builds had "Bars only" as a glow style; it is the Icon box now.
  if s.glow == "bars" then s.glow, s.icon = "proc", false end
  if s.icon == nil then s.icon = true end
  return s
end

-- Every spell in the list: this class's suggestions, then the ones you added.
-- { key, preset, custom, s, name, icon, cast, known }
function W:Entries()
  local learned, book, custom, unknown = {}, {}, {}, {}
  local names = {}
  local function make(id, p, isCustom)
    local name = spellName(id)
    local cast, have
    local byName = nameInfoID(name)
    if byName and known(byName) then cast, have = byName, true end
    if not cast then
      local ids = { id }
      for _, r in ipairs(p and p.ranks or {}) do ids[#ids + 1] = r end
      for _, rid in ipairs(ids) do if known(rid) then cast, have = rid, true end end
    end
    if name then names[name] = true end
    return {
      key = id, preset = p, custom = isCustom, s = self:Settings(id),
      name = name, icon = spellIcon(cast or id), cast = cast or byName or id, known = have or false,
    }
  end
  for _, p in ipairs(W.PRESETS[W.class or ""] or {}) do
    local e = make(p.id, p, false)
    table.insert(e.known and learned or unknown, e)
  end
  for _, id in ipairs(db().custom) do
    local name = spellName(id)
    if not presetFor(id) and not (name and names[name]) then custom[#custom + 1] = make(id, nil, true) end
  end
  -- Every other spell in your spellbook with a cooldown: Forever's own spells too.
  for _, b in ipairs(self.book or self:ScanBook() or {}) do
    if not names[b.name] then
      local e = make(self:KeyFor(b.name, b.id), nil, false)
      e.book = true
      book[#book + 1] = e
    end
  end
  local out = {}
  for _, list in ipairs({ learned, book, custom, unknown }) do
    for _, e in ipairs(list) do out[#out + 1] = e end
  end
  return out
end

-- ---------------------------------------------------------------------------
-- Spellbook: every castable spell with a cooldown of 10 s or more, the highest rank of each. Shorter ones are
-- the rotation (Mortal Strike, Earth Shock, Shield Slam) and would only crowd the list; they can still be added.
-- Both the C_SpellBook API and the classic one (as Clique does). Read out of combat only.
-- ---------------------------------------------------------------------------
W.MIN_BOOK_CD = 10000 -- ms

local function bookBank()
  if Enum and Enum.SpellBookSpellBank then return Enum.SpellBookSpellBank.Player end
  return "spell"
end

local function numTabs()
  if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then return C_SpellBook.GetNumSpellBookSkillLines() end
  if GetNumSpellTabs then return GetNumSpellTabs() end
  return 0
end

-- offset, count, hidden (off-spec or hidden tabs are skipped)
local function tabRange(i)
  if C_SpellBook and C_SpellBook.GetSpellBookSkillLineInfo then
    local info = C_SpellBook.GetSpellBookSkillLineInfo(i)
    if type(info) ~= "table" then return 0, 0, true end
    return info.itemIndexOffset or 0, info.numSpellBookItems or 0, info.shouldHide == true or info.offSpecID ~= nil
  end
  local _, _, offset, n, _, offSpec, hide = GetSpellTabInfo(i)
  return offset or 0, n or 0, hide == true or (num(offSpec) and offSpec ~= 0)
end

-- The spell ID at a spellbook slot, or nil if it isn't a castable spell.
local function bookSpell(idx, bank)
  if C_SpellBook and C_SpellBook.GetSpellBookItemType then
    local t, actionId, spellId = C_SpellBook.GetSpellBookItemType(idx, bank)
    if Enum and Enum.SpellBookItemType and t ~= Enum.SpellBookItemType.Spell then return nil end
    return spellId or actionId
  end
  local t, id = GetSpellBookItemInfo(idx, bank)
  if t ~= "SPELL" then return nil end
  return id
end

local function passive(id)
  local fn = (C_Spell and C_Spell.IsSpellPassive) or IsPassiveSpell
  if not fn then return false end
  local ok, p = pcall(fn, id)
  return ok and p == true
end

local function baseCooldown(id)
  if not GetSpellBaseCooldown then return nil end
  local ok, ms = pcall(GetSpellBaseCooldown, id)
  if ok and num(ms) then return ms end
end

-- { { id, name } } sorted by name; nil in combat before the first scan.
function W:ScanBook()
  if InCombatLockdown() then return self.book end
  local byName = {}
  local bank = bookBank()
  local okN, n = pcall(numTabs)
  for tab = 1, (okN and num(n)) and n or 0 do
    local okT, offset, count, hidden = pcall(tabRange, tab)
    if okT and num(offset) and num(count) and not hidden then
      for idx = offset + 1, offset + count do
        local okS, id = pcall(bookSpell, idx, bank)
        if okS and num(id) and not passive(id) then
          local name = spellName(id)
          local cd = baseCooldown(id)
          if name and cd and cd >= W.MIN_BOOK_CD then byName[name] = id end -- later ranks come later
        end
      end
    end
  end
  local out = {}
  for name, id in pairs(byName) do out[#out + 1] = { id = id, name = name } end
  table.sort(out, function(a, b) return a.name < b.name end)
  self.book = out
  return out
end

-- A spellbook spell keeps the settings saved under any rank of it, so a new rank changes nothing.
function W:KeyFor(name, id)
  for key in pairs(db().spells) do
    if key ~= id and spellName(key) == name then return key end
  end
  return id
end

function W:Add(id)
  if not id then return false end
  if presetFor(id) then
    self:Settings(id).on = true
  else
    local list = db().custom
    local have = false
    for _, v in ipairs(list) do if v == id then have = true end end
    if not have then list[#list + 1] = id end
    self:Settings(id).on = true
  end
  self:Rebuild()
  return true
end

function W:Remove(id)
  local list = db().custom
  for i = #list, 1, -1 do if list[i] == id then table.remove(list, i) end end
  if presetFor(id) then self:Settings(id).on = false else db().spells[id] = nil end
  self:Rebuild()
end

-- ---------------------------------------------------------------------------
-- Glows (made once per frame and style; every one is optional on this client)
-- ---------------------------------------------------------------------------
local function makePulse(region, from, to)
  local anim = region:CreateAnimationGroup()
  anim:SetLooping("BOUNCE")
  local fade = anim:CreateAnimation("Alpha")
  fade:SetFromAlpha(from or 1)
  fade:SetToAlpha(to or 0.25)
  fade:SetDuration(0.6)
  fade:SetSmoothing("IN_OUT")
  return anim
end

-- Four strips along the inside edges of `frame`: a ring that leaves the middle clear.
local function addRing(frame, layer, r, g, b, width)
  local t = {}
  for i = 1, 4 do
    t[i] = frame:CreateTexture(nil, layer)
    t[i]:SetColorTexture(r, g, b, 1)
  end
  t[1]:SetPoint("TOPLEFT"); t[1]:SetPoint("TOPRIGHT"); t[1]:SetHeight(width)
  t[2]:SetPoint("BOTTOMLEFT"); t[2]:SetPoint("BOTTOMRIGHT"); t[2]:SetHeight(width)
  t[3]:SetPoint("TOPLEFT", 0, -width); t[3]:SetPoint("BOTTOMLEFT", 0, width); t[3]:SetWidth(width)
  t[4]:SetPoint("TOPRIGHT", 0, -width); t[4]:SetPoint("BOTTOMRIGHT", 0, width); t[4]:SetWidth(width)
  return t
end

-- What the addon keeps about its frames (glow, cover, placement), apart from the frames themselves.
local cues = setmetatable({}, { __mode = "k" })
local function C(frame)
  local c = cues[frame]
  if not c then c = {}; cues[frame] = c end
  return c
end

local MAKERS = {}

-- The proc swirl reaches a fifth of the icon past its edges. On an icon with a cover (PoM) it is
-- cut off at the edges instead: same size swirl, the part outside the icon is not drawn, so the
-- cover hides it without a black frame over the next icon.
function W.FitProc(box)
  local cue = C(box)
  local alert = cue.procAlert
  if not alert then return end
  local pad = math.floor((box:GetWidth() or 40) * 0.2 + 0.5)
  local clipped = cue.inside and cue.procClip and pcall(cue.procClip.SetClipsChildren, cue.procClip, true)
  if not cue.inside and cue.procClip then pcall(cue.procClip.SetClipsChildren, cue.procClip, false) end
  cue.procPad = clipped and 0 or pad
  alert:ClearAllPoints()
  alert:SetPoint("TOPLEFT", -pad, pad)
  alert:SetPoint("BOTTOMRIGHT", pad, -pad)
end

-- Blizzard's proc swirl, its loop only.
function MAKERS.proc(box)
  local clip = CreateFrame("Frame", nil, box)
  clip:SetAllPoints()
  clip:SetFrameLevel(box:GetFrameLevel() + 1)
  local ok, alert = pcall(CreateFrame, "Frame", nil, clip, "ActionButtonSpellAlertTemplate")
  if not (ok and alert and alert.ProcLoop and alert.ProcLoopFlipbook) then return end
  alert:SetScript("OnShow", nil)
  alert:SetScript("OnHide", nil)
  alert:SetFrameStrata(box:GetFrameStrata())
  alert:SetFrameLevel(box:GetFrameLevel() + 1)
  C(box).procAlert = alert
  C(box).procClip = clip
  W.FitProc(box)
  if alert.ProcStartFlipbook then alert.ProcStartFlipbook:Hide() end
  if alert.ProcAltGlow then alert.ProcAltGlow:Hide() end
  pcall(alert.ProcLoopFlipbook.SetAtlas, alert.ProcLoopFlipbook, "UI-HUD-ActionBar-Proc-Loop-Flipbook")
  alert.ProcLoopFlipbook:Show()
  alert.ProcLoopFlipbook:SetAlpha(1)
  return alert, alert.ProcLoop
end

-- A pulsing gold ring inside the edges.
function MAKERS.ring(box)
  local f = CreateFrame("Frame", nil, box)
  f:SetAllPoints()
  f:SetFrameLevel(box:GetFrameLevel() + 2)
  addRing(f, "OVERLAY", 1, 0.82, 0.3, 3)
  return f, makePulse(f)
end

-- The icon brightens and fades.
function MAKERS.flash(box)
  local t = box:CreateTexture(nil, "OVERLAY")
  t:SetAllPoints()
  t:SetColorTexture(1, 1, 1, 1)
  t:SetBlendMode("ADD")
  return t, makePulse(t, 0, 0.45)
end

-- Sparkles round the edge: the pet-autocast shine, under whichever name this client has it.
function MAKERS.sparkles(box)
  local ok, f = pcall(CreateFrame, "Frame", nil, box, "AutoCastOverlayTemplate")
  if ok and f and f.ShowAutoCastEnabled then
    f:SetAllPoints()
    return f, {
      Play = function() pcall(f.ShowAutoCastEnabled, f, true) end,
      Stop = function() pcall(f.ShowAutoCastEnabled, f, false) end,
    }
  end
  ok, f = pcall(CreateFrame, "Frame", nil, box, "AutoCastShineTemplate")
  if ok and f and AutoCastShine_AutoCastStart then
    f:SetAllPoints()
    return f, {
      Play = function() pcall(AutoCastShine_AutoCastStart, f) end,
      Stop = function() pcall(AutoCastShine_AutoCastStop, f) end,
    }
  end
end

local function showGlow(frame, on)
  local cue = C(frame)
  if not cue.glow then return end
  cue.glow:SetShown(on)
  if on then pcall(cue.pulse.Play, cue.pulse) else pcall(cue.pulse.Stop, cue.pulse) end
end

-- Puts glow `key` on a cue (an icon or a ring). Falls back to the gold ring if the client can't make it.
local function setGlow(frame, key, on)
  local cue = C(frame)
  if cue.glowKey == key then showGlow(frame, on); return end
  showGlow(frame, false)
  cue.glow, cue.pulse, cue.glowKey = nil, nil, key
  if key == "none" then return end
  cue.made = cue.made or {}
  local made = cue.made[key]
  if not made then
    local ok, glow, pulse = pcall(MAKERS[key] or MAKERS.ring, frame)
    if not (ok and glow and pulse) and key ~= "ring" then
      ok, glow, pulse = pcall(MAKERS.ring, frame)
    end
    if not (ok and glow and pulse) then return end
    glow:Hide()
    made = { glow = glow, pulse = pulse }
    cue.made[key] = made
  end
  cue.glow, cue.pulse = made.glow, made.pulse
  showGlow(frame, on)
end

-- ---------------------------------------------------------------------------
-- Covers: Blizzard draws your buff from the spell over a cue while it's on anyone in the group.
-- One AuraContainer per unit token, built out of combat only, as DBM and PoM Ready do.
-- ---------------------------------------------------------------------------
local COVER_UNITS = { "player", "pet" }
for i = 1, 4 do
  COVER_UNITS[#COVER_UNITS + 1] = "party" .. i
  COVER_UNITS[#COVER_UNITS + 1] = "partypet" .. i
end
for i = 1, 40 do
  COVER_UNITS[#COVER_UNITS + 1] = "raid" .. i
  COVER_UNITS[#COVER_UNITS + 1] = "raidpet" .. i
end

W.auraSets = {} -- [key] = { [spellID] = 1 }: what a cover shows, fixed once its containers exist

-- Every ID of the spell and of the buff it leaves: ranks, known buff IDs, IDs found by name, IDs learned before.
function W:AuraSet(e)
  local set = W.auraSets[e.key]
  if set then return set end
  set = { [e.key] = 1 }
  if num(e.cast) then set[e.cast] = 1 end
  local p = e.preset
  for _, id in ipairs(p and p.ranks or {}) do set[id] = 1 end
  for _, id in ipairs(p and p.auras or {}) do set[id] = 1 end
  for id in pairs(db().auraIDs[e.key] or {}) do set[id] = 1 end
  if e.name then
    for _, span in ipairs(p and p.scan or {}) do
      for id = span[1], span[2] do
        if spellName(id) == e.name then set[id] = 1 end
      end
    end
  end
  W.auraSets[e.key] = set
  return set
end

local coverWarned
local function warnCover(err)
  if coverWarned then return end
  coverWarned = true
  RL:Print("Watch: couldn't set up the \"Out\" cover (%s). The glow may show while your buff is still out.", tostring(err))
end

-- Stacks the containers on `area` at frame level `level`. init(button, unit) styles each AuraButton the game
-- makes: addon code can't touch them later while auras are secret.
local function addCovers(parent, area, level, ids, init)
  if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer") end
  for _, unit in ipairs(COVER_UNITS) do
    local ok, err = pcall(function()
      local c = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
      c:SetAllPoints(area)
      c:SetFrameLevel(level)
      pcall(c.EnableMouse, c, false)
      c:AddAuraSlot("WATCH", "HELPFUL|PLAYER", {
        sortMethod = 0,
        sortDirection = 0,
        candidateFilters = { includeSpellIDs = ids },
        initializeFrame = function(button) init(button, unit) end,
      })
      c:SetUnit(unit)
      c:SetShown(true)
      c:SetEnabled(true)
    end)
    if not ok then warnCover(err); return false end
  end
  return true
end

-- Time left and charges left, drawn only into regions handed to the AuraButton.
local function addAuraInfo(button, holder, inset)
  pcall(function()
    local swipe = CreateFrame("Cooldown", nil, holder, "CooldownFrameTemplate")
    swipe:SetPoint("TOPLEFT", inset, -inset)
    swipe:SetPoint("BOTTOMRIGHT", -inset, inset)
    swipe:SetReverse(true)
    pcall(swipe.SetSwipeColor, swipe, 0, 0, 0, 0.45) -- a light shade for the time left, not a black wedge
    swipe:SetDrawEdge(false)
    swipe:SetDrawBling(false)
    swipe:SetHideCountdownNumbers(true)
    button:SetDurationCooldown(swipe)
  end)
  pcall(function()
    local overlay = CreateFrame("Frame", nil, holder)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(holder:GetFrameLevel() + 3)
    local count = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    count:SetPoint("BOTTOMRIGHT", -inset - 2, inset + 2)
    button:SetApplicationCount(count, {})
  end)
end

local nameLabels = {} -- [label] = unit token

-- The icon's cover: the dim icon on a black back wide enough to hide any glow, and who has the buff.
-- A cover's black back reaches just past the icon as far as the chosen glow does, so it hides the glow
-- and nothing more: only the proc glow reaches outside the icon.
local function fitBack(back, icon)
  local cue = C(icon)
  local pad = cue.glowKey == "proc" and (cue.procPad or 0) or 0
  back:ClearAllPoints()
  back:SetPoint("TOPLEFT", icon, "TOPLEFT", -pad, pad)
  back:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", pad, -pad)
end

local function fitBacks(icon)
  for _, back in ipairs(C(icon).backs or {}) do pcall(fitBack, back, icon) end
end

local function iconCover(icon, texture)
  return function(button, unit)
    pcall(function()
      button:EnableMouse(false)
      button:ClearAllPoints()
      button:SetPoint("TOPLEFT", icon, "TOPLEFT", -MAX_PAD, MAX_PAD)
      button:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", MAX_PAD, -MAX_PAD)
      button:SetFrameLevel(icon:GetFrameLevel() + 11)
      local back = button:CreateTexture(nil, "BACKGROUND")
      back:SetColorTexture(0, 0, 0, 1)
      local backs = C(icon).backs or {}
      C(icon).backs = backs
      backs[#backs + 1] = back
      fitBack(back, icon)
      local art = button:CreateTexture(nil, "BORDER")
      art:SetAllPoints(icon)
      art:SetTexture(texture)
      art:SetVertexColor(0.65, 0.65, 0.65) -- dimmed, still easy to see: "out, not ready to recast"
    end)
    addAuraInfo(button, button, MAX_PAD)
    pcall(function()
      local label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      label:SetPoint("TOP", icon, "BOTTOM", 0, -MAX_PAD - 1)
      label:SetText((UnitName(unit))) -- may be secret in combat; SetText takes it as is
      nameLabels[label] = unit
    end)
  end
end

-- An action-bar ring's cover: a dark ring over the gold one, so the button stays in view.
local function ringCover(ring)
  return function(button)
    pcall(function()
      button:EnableMouse(false)
      button:ClearAllPoints()
      button:SetAllPoints(ring)
      button:SetFrameLevel(ring:GetFrameLevel() + 5)
      local look = CreateFrame("Frame", nil, button)
      look:SetAllPoints()
      addRing(look, "ARTWORK", 0.1, 0.1, 0.1, BAR_PAD)
    end)
    -- It sits over the action button: it must never take a click.
    pcall(button.SetHitRectInsets, button, 1000, 1000, 1000, 1000)
  end
end

local function updateNames()
  for label, unit in pairs(nameLabels) do pcall(label.SetText, label, (UnitName(unit))) end
end

-- ---------------------------------------------------------------------------
-- The icon bar
-- ---------------------------------------------------------------------------
local bar, mover
W.icons = {}   -- [key] = icon frame
W.active = {}  -- entries on the bar now
W.states = {}  -- [key] = { ready, readySince, notReadySince }
W.inCombat = false

local function savePoint()
  local point, _, relPoint, x, y = bar:GetPoint(1)
  db().point = { point, relPoint, x, y }
end

local function buildBar()
  bar = CreateFrame("Frame", "NemuxWatchBar", UIParent)
  bar:SetSize(40, 40)
  bar:SetFrameStrata("MEDIUM")
  bar:SetClampedToScreen(true)
  bar:SetMovable(true)
  local p = db().point
  if type(p) == "table" and p[1] then
    bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    bar:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
  end

  -- The handle shows while unlocked; the icons themselves never take the mouse.
  mover = CreateFrame("Frame", nil, UIParent)
  mover:SetFrameStrata("HIGH")
  mover:SetAllPoints(bar)
  mover:EnableMouse(true)
  mover:RegisterForDrag("LeftButton")
  local tint = mover:CreateTexture(nil, "BACKGROUND")
  tint:SetAllPoints()
  tint:SetColorTexture(0.2, 0.8, 0.3, 0.4)
  local hint = mover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hint:SetPoint("BOTTOM", mover, "TOP", 0, 4)
  hint:SetText("Spell watch: drag to move, right-click to lock")
  mover:SetScript("OnDragStart", function() bar:StartMoving() end)
  mover:SetScript("OnDragStop", function()
    bar:StopMovingOrSizing()
    bar:SetUserPlaced(false)
    savePoint()
  end)
  mover:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then W:SetLocked(true) end
  end)
  mover:Hide()

  -- One driver for the readings, cheap when nothing is watched.
  local acc = 0
  bar:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + (elapsed or 0)
    if acc < TICK then return end
    acc = 0
    W:Tick()
  end)
  bar:Show()
end

local function makeIcon()
  local f = CreateFrame("Frame", nil, bar)
  f:SetSize(db().size or 40, db().size or 40) -- glows are sized from it when made
  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetAllPoints()
  f.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.cooldown = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
  f.cooldown:SetAllPoints()
  pcall(f.cooldown.SetDrawEdge, f.cooldown, false)
  pcall(f.cooldown.SetDrawBling, f.cooldown, false) -- no flash ring when the cooldown ends
  f:EnableMouse(false)
  return f
end

function W:Visible()
  if not db().locked then return true end
  local ok, grouped = pcall(IsInGroup)
  if not ok then grouped = nil end
  return W.Allowed(db().show, grouped, W.inCombat)
end

-- Places the icons left to right. "Only when ready" leaves out the ones on cooldown.
function W:Layout()
  if not bar then return end
  local size = db().size or 40
  local visible = self:Visible()
  local x = 0
  for _, f in pairs(self.icons) do C(f).placed = false end
  for _, e in ipairs(self.active) do
    local f = self.icons[e.key]
    local st = self.states[e.key]
    local show = visible and e.s.icon ~= false and (not db().onlyReady or not db().locked or (st and st.ready))
    if show then
      f:ClearAllPoints()
      f:SetSize(size, size)
      f:SetPoint("LEFT", bar, "LEFT", x, 0)
      x = x + size + SPACING
      C(f).placed = true
    end
  end
  for _, f in pairs(self.icons) do f:SetShown(C(f).placed == true) end
  bar:SetSize(math.max(size, x - SPACING), size)
  if mover then mover:SetShown(not db().locked) end
  self:ShowRings()
  if self.ProcPlaceholders then self:ProcPlaceholders() end
end

local function sweep(e)
  local f = W.icons[e.key]
  if not f then return end
  local cdf = f.cooldown
  -- Only a real cooldown gets the sweep: Forever ignores "leave out the GCD", and every cast swept every icon.
  -- isActive / isOnGCD stay readable in combat.
  local okC, cd0 = pcall(C_Spell.GetSpellCooldown, e.cast)
  if okC and type(cd0) == "table" and not secret(cd0) and not secret(cd0.isActive) and not secret(cd0.isOnGCD)
    and (cd0.isActive == false or cd0.isOnGCD == true) then
    pcall(cdf.Clear, cdf)
    return
  end
  if C_Spell and C_Spell.GetSpellCooldownDuration and cdf.SetCooldownFromDurationObject then
    local ok, d = pcall(C_Spell.GetSpellCooldownDuration, e.cast, true) -- true: leave out the GCD
    if not ok then ok, d = pcall(C_Spell.GetSpellCooldownDuration, e.cast) end
    if ok and type(d) ~= "nil" and pcall(cdf.SetCooldownFromDurationObject, cdf, d) then return end
  end
  local ok, cd = pcall(C_Spell.GetSpellCooldown, e.cast)
  if ok and type(cd) == "table" and not secret(cd) and num(cd.startTime) and num(cd.duration) and cd.duration > 1.5 then
    pcall(cdf.SetCooldown, cdf, cd.startTime, cd.duration)
  else
    pcall(cdf.Clear, cdf)
  end
end

function W:Sweep()
  for _, e in ipairs(self.active) do sweep(e) end
end

-- Builds the "Out" cover for an icon, out of combat only.
local function coverIcon(e)
  local f = W.icons[e.key]
  if not f or C(f).covered or not e.s.cover then return end
  if InCombatLockdown() then W.coversPending = true; return end
  C(f).covered = true
  local area = f:CreateTexture()
  area:SetPoint("TOPLEFT", -40, MAX_PAD)
  area:SetPoint("BOTTOMRIGHT", 40, -MAX_PAD - 24)
  addCovers(f, area, f:GetFrameLevel() + 10, W:AuraSet(e), iconCover(f, e.icon))
end

-- The entries that go on the bar: ticked, and known (or added by hand).
function W:Rebuild()
  if not RL.charDB then return end
  if not bar then buildBar() end
  local list = {}
  for _, e in ipairs(self:Entries()) do
    if e.s.on and (e.known or e.custom) then
      list[#list + 1] = e
      local f = self.icons[e.key]
      if not f then f = makeIcon(); self.icons[e.key] = f end
      f.tex:SetTexture(e.icon)
      if not self.states[e.key] then
        local t = GetTime()
        self.states[e.key] = { readySince = t, notReadySince = t }
      end
      local st = self.states[e.key]
      C(f).inside = e.s.cover and true or nil
      setGlow(f, e.s.glow or "proc", st.ready == true)
      if not InCombatLockdown() then pcall(W.FitProc, f) end
      fitBacks(f)
      f.tex:SetDesaturated(st.ready ~= true)
      coverIcon(e)
    end
  end
  self.active = list
  self:Layout()
  self:Sweep()
  self:ScanBars()
  if self.RefreshConfig then self:RefreshConfig() end
  if RL.UI and RL.UI.RefreshIfVisible then RL.UI:RefreshIfVisible("me") end
end

-- ---------------------------------------------------------------------------
-- Action bars: a gold ring on every default action button that holds a watched spell (matched by name,
-- so any rank). Made and moved out of combat only; nothing in it takes the mouse.
-- ---------------------------------------------------------------------------
local BARS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton",
  "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }
W.rings = {} -- [action button] = { [key] = ring }

local function slotOf(button)
  local slot = button.action
  if secret(slot) or type(slot) ~= "number" then
    local ok, s = pcall(button.CalculateAction, button)
    slot = ok and s or nil
  end
  if num(slot) and slot > 0 then return slot end
end

local function makeRing(button, e)
  local ring = CreateFrame("Frame", nil, button)
  ring:SetAllPoints(button)
  ring:SetFrameLevel(button:GetFrameLevel() + 6)
  ring:EnableMouse(false)
  if e.s.cover then addCovers(ring, ring, ring:GetFrameLevel() + 2, W:AuraSet(e), ringCover(ring)) end
  return ring
end

function W:ScanBars()
  if InCombatLockdown() then self.barsPending = true; return end
  self.barsPending = false
  local byName = {}
  for _, e in ipairs(self.active) do
    if e.s.bars and e.name then byName[e.name] = e end
  end
  local any = next(byName) ~= nil
  for _, prefix in ipairs(BARS) do
    for i = 1, 12 do
      local button = _G[prefix .. i]
      if button then
        local e
        local slot = any and slotOf(button)
        if slot then
          local ok, kind, id = pcall(GetActionInfo, slot)
          if ok and not secret(kind) and kind == "spell" and num(id) then
            local n = spellName(id)
            e = n and byName[n]
          end
        end
        local set = self.rings[button]
        if e and not (set and set[e.key]) then
          set = set or {}
          self.rings[button] = set
          set[e.key] = makeRing(button, e)
        end
        for key, ring in pairs(set or {}) do
          C(ring).e = (e and key == e.key) and e or nil
        end
      end
    end
  end
  self:ShowRings()
end

-- The watched spell a ring's button holds now, or nil (for tests).
function W.RingSpell(ring) return C(ring).e end

-- Rings show while their spell is on the button and the bar may show; the glow follows the spell.
function W:ShowRings()
  local visible = self:Visible()
  for _, set in pairs(self.rings) do
    for key, ring in pairs(set) do
      local e = C(ring).e
      ring:SetShown(e ~= nil and visible)
      local st = self.states[key]
      setGlow(ring, "ring", e ~= nil and st ~= nil and st.ready == true)
    end
  end
end

-- ---------------------------------------------------------------------------
-- Readings
-- ---------------------------------------------------------------------------
local function draw(e, ready)
  local f = W.icons[e.key]
  if f then
    f.tex:SetDesaturated(not ready)
    setGlow(f, e.s.glow or "proc", ready)
  end
  for _, set in pairs(W.rings) do
    local ring = set[e.key]
    if ring and C(ring).e then setGlow(ring, "ring", ready) end
  end
end

W.alerts = {} -- names alerted, for tests and /rq watch debug

function W:Alert(e)
  if not self:Visible() then return end
  local name = e.name or "Spell"
  if e.s.sound and PlaySound then
    pcall(PlaySound, (SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3) or 12889)
  end
  if e.s.text and RL.Notify then RL.Notify.Shout(name .. " ready", "ok") end
  self.alerts[#self.alerts + 1] = name
  if #self.alerts > 20 then table.remove(self.alerts, 1) end
end

-- Reads every watched spell. Runs every TICK seconds while the bar exists.
function W:Tick()
  local t = GetTime()
  local relayout = false
  for _, e in ipairs(self.active) do
    local st = self.states[e.key]
    local readyNow
    if self.testUntil and t < self.testUntil and (not self.testKeys or self.testKeys[e.key]) then
      readyNow = true
    else
      local okCd, cd = pcall(C_Spell.GetSpellCooldown, e.cast)
      local okUse, usable = pcall(C_Spell.IsSpellUsable, e.cast)
      local okR, r = pcall(W.IsReady, cd, usable)
      readyNow = okCd and okUse and okR and r
    end
    if readyNow then st.notReadySince = t else st.readySince = t end
    local now = W.ShowReady(st.ready, t - st.readySince, t - st.notReadySince)
    if now ~= st.ready then
      local was = st.ready
      st.ready = now
      draw(e, now)
      if db().onlyReady then relayout = true end
      if was == false and now then self:Alert(e) end
    end
  end
  if self.testUntil and t >= self.testUntil then self.testUntil, self.testKeys = nil, nil end
  if relayout then self:Layout() end
end

-- Every ticked icon reads ready for 5 seconds: to see the glows, sounds and text.
-- Icons dim at once, then read ready for `secs`: the glow, sound and text come on as they would in a fight.
-- key: one spell only (a glow preview), or nil for all.
function W:Test(key, secs)
  local t = GetTime()
  self.testUntil = t + (secs or 5)
  self.testKeys = key and { [key] = true } or nil
  local n = 0
  for _, e in ipairs(self.active) do
    if not key or e.key == key then
      n = n + 1
      local st = self.states[e.key]
      st.ready, st.readySince, st.notReadySince = false, t, t
      draw(e, false)
    end
  end
  if db().onlyReady then self:Layout() end
  if key then return n end
  if n == 0 then
    local ticked = {}
    for _, e in ipairs(self:Entries()) do
      if e.s.on and not e.known then ticked[#ticked + 1] = e.name or tostring(e.key) end
    end
    if #ticked > 0 then
      RL:Print("Nothing to test: %s is ticked, but this character doesn't know it. /rq watch debug says more.",
        table.concat(ticked, ", "))
    else
      RL:Print("Nothing to test: tick a spell in /rq watch first (the On column).")
    end
  elseif not self:Visible() then
    RL:Print("Test: the icons are hidden right now (Show: %s). Set Show to Always in /rq watch.",
      W.SHOW_LABEL[db().show] or "?")
  else
    RL:Print("Test: %d icon(s) glow for %d seconds. Can't find them? Tick \"Move icons\" in /rq watch.", n, secs or 5)
  end
  return n
end

function W:ResetPosition()
  db().point = nil
  if not bar then return end
  bar:ClearAllPoints()
  bar:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
end

function W:SetLocked(on)
  db().locked = on and true or false
  self:Layout()
  if self.RefreshConfig then self:RefreshConfig() end
end

-- Out of combat, after a cast or a fight: remembers the IDs of your buffs from watched spells on group members,
-- so the "Out" cover knows them from the next reload on.
function W:LearnAuras()
  if InCombatLockdown() then return end
  local byName = {}
  for _, e in ipairs(self.active) do
    if e.s.cover and e.name then byName[e.name] = e end
  end
  if not next(byName) then return end
  for _, unit in ipairs(COVER_UNITS) do
    if UnitExists and UnitExists(unit) then
      for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL|PLAYER")
        if not (ok and type(aura) == "table") or secret(aura) or secret(aura.name) or secret(aura.spellId) then break end
        local e = byName[aura.name]
        if e and num(aura.spellId) and not self:AuraSet(e)[aura.spellId] then
          local learned = db().auraIDs[e.key] or {}
          db().auraIDs[e.key] = learned
          learned[aura.spellId] = true
          RL:Debug("Watch: learned buff %d for %s (used after /reload)", aura.spellId, e.name)
        end
      end
    end
  end
end

-- /rq watch debug: what the game says about each ticked spell, right now.
function W:Debug()
  local function show(v)
    if secret(v) then return "SECRET" end
    return tostring(v)
  end
  RL:Print("Watch: %d on the bar, combat %s, show %s, visible %s.", #self.active, tostring(W.inCombat),
    db().show, tostring(self:Visible()))
  for _, e in ipairs(self:Entries()) do
    if e.s.on then
      local okCd, cd = pcall(C_Spell.GetSpellCooldown, e.cast)
      local okUse, usable = pcall(C_Spell.IsSpellUsable, e.cast)
      local active, gcd = "?", "?"
      if okCd and type(cd) == "table" and not secret(cd) then active, gcd = show(cd.isActive), show(cd.isOnGCD) end
      local st = self.states[e.key]
      RL:Print("%s (%s → cast %s): known %s, isActive %s, isOnGCD %s, usable %s, ready %s",
        e.name or "?", tostring(e.key), tostring(e.cast), tostring(e.known), active, gcd,
        okUse and show(usable) or "error", tostring(st and st.ready))
    end
  end
end


-- ---------------------------------------------------------------------------
-- Procs: buffs on you that say "cast this now" (Clearcasting, Shadow Trance, Missile Barrage...).
-- Forever hides your buffs from addons in combat, so the addon never reads them: it asks the game to draw
-- them. An AuraContainer slot per proc holds our icon, and the GAME shows it while the buff is on you, with
-- its real time left and stacks. "Bars": a slot per action button holding the spell the proc is for, with a
-- gold ring, shown the same way. Slots are made out of combat; turning one on or off works any time.
-- Buff IDs: Forever's game data, as listed by ProcDoc (procs it tracks), checked with C_Spell.GetSpellName.
-- ---------------------------------------------------------------------------
local REVELATION = { 1248808, 1323377, 1323392, 1323400, 1323410, 1323418, 1323419 } -- weapon enchant proc

-- key: saved settings key. buffs: the buff's IDs. use: spells it is for (their buttons glow with "Bars").
W.PROCS = {
  WARLOCK = {
    { key = "shadowtrance", buffs = { 17941 }, use = { 686 } },      -- Shadow Trance -> Shadow Bolt
    { key = "decimation", buffs = { 440873 }, use = { 6353 } },      -- Decimation -> Soul Fire
    { key = "revelation", buffs = REVELATION },
  },
  MAGE = {
    { key = "clearcasting", buffs = { 12536 } },                     -- Clearcasting
    { key = "missilebarrage", buffs = { 400589 }, use = { 5143 } },  -- Missile Barrage -> Arcane Missiles
    { key = "fingers", buffs = { 400670, 400669 } },                 -- Fingers of Frost
    { key = "heatingup", buffs = { 400625 }, use = { 11366 } },      -- Heating Up -> Pyroblast
    { key = "wakeoffire", buffs = { 1312934 }, use = { 2136 } },     -- Wake of Fire -> Fire Blast
    { key = "revelation", buffs = REVELATION },
  },
  DRUID = {
    { key = "clearcasting", buffs = { 16870 } },                     -- Omen of Clarity
    { key = "naturesgrace", buffs = { 16886 } },                     -- Nature's Grace
    { key = "eclipse", buffs = { 408255 }, use = { 2912 } },         -- Eclipse -> Starfire
    { key = "revelation", buffs = REVELATION },
  },
  SHAMAN = {
    { key = "clearcasting", buffs = { 16246 } },                     -- Elemental Focus
    { key = "flurry", buffs = { 16257 } },                           -- Flurry
    { key = "maelstrom", buffs = { 408505 }, use = { 403 } },        -- Maelstrom Weapon -> Lightning Bolt
    { key = "revelation", buffs = REVELATION },
  },
  HUNTER = {
    { key = "quickshots", buffs = { 6150 } },                        -- Quick Shots
    { key = "rapidkilling", buffs = { 415407 }, use = { 19434 } },   -- Rapid Killing -> Aimed Shot
  },
  WARRIOR = {
    { key = "enrage", buffs = { 12880 } },                           -- Enrage
  },
  PRIEST = {
    { key = "holypurpose", buffs = { 1284536 }, use = { 15237 } },   -- Holy Purpose -> Holy Nova
    { key = "revelation", buffs = REVELATION },
  },
  PALADIN = {
    { key = "infusion", buffs = { 437063 }, use = { 635 } },         -- Infusion of Light -> Holy Light
    { key = "revelation", buffs = REVELATION },
  },
  ROGUE = {
    { key = "remorseless", buffs = { 14143 }, use = { 1752, 53 } },  -- Remorseless -> Sinister Strike, Backstab
  },
}

W.procSlots = {}   -- [slot key] = true while on
W.procButtons = {} -- [proc key] = the game's button for its icon (to move it out of combat)

local function procSettings(key)
  local all = db().procs
  local s = all[key]
  if type(s) ~= "table" then
    s = { on = false, bars = true }
    all[key] = s
  end
  return s
end

-- This class's procs, then the ones added by hand ({ key, buffs, name, custom }; buffs is empty until the
-- addon has seen the buff once, for one added by name).
local function procList()
  local out = {}
  for _, p in ipairs(W.PROCS[W.class or ""] or {}) do out[#out + 1] = p end
  for _, c in ipairs(db().customProcs) do
    local buffs = {}
    for id in pairs(c.ids or {}) do buffs[#buffs + 1] = id end
    table.sort(buffs)
    out[#out + 1] = { key = c.key, buffs = buffs, name = c.name, custom = true }
  end
  return out
end

-- { key, proc, s, name, icon, custom, pending } for the settings window.
function W:ProcEntries()
  local out = {}
  for _, p in ipairs(procList()) do
    local id = p.buffs[1]
    out[#out + 1] = { key = p.key, proc = p, s = procSettings(p.key), name = p.name or (id and spellName(id)),
      icon = id and spellIcon(id) or QUESTION, known = true, cast = id, custom = p.custom, pending = id == nil }
  end
  return out
end

-- Adds a proc by its buff's spell ID, a spell link or the buff's name. A name alone starts working once the
-- addon sees that buff on you out of combat and learns its ID.
function W:AddProc(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil end
  local id = tonumber(text:match("[Ss]pell:(%d+)") or text:match("^(%d+)$"))
  local name
  if id then
    name = spellName(id)
    if not name then return nil end
  else
    name = text:match("%[(.-)%]") or text
  end
  local list = db().customProcs
  local c
  for _, have in ipairs(list) do
    if have.name:lower() == name:lower() then c = have end
  end
  if not c then
    c = { key = "c:" .. name:lower(), name = name, ids = {} }
    list[#list + 1] = c
  end
  if id then c.ids[id] = true end
  procSettings(c.key).on = true
  self:LearnProcs()
  self:BuildProcs()
  self:FindProcIDs(c)
  return c
end

-- A proc added by name with no ID yet: looks for every spell with that name.
function W:FindProcIDs(c)
  if not next(c.ids) and not c.scanning then
    c.scanning = true
    RL:Print("Watch: looking for spells named %s, a few seconds...", c.name)
    self:ScanName(c.name, function(ids)
      c.scanning = nil
      if #ids == 0 then
        RL:Print("Watch: no spell is named \"%s\". It's learned when the buff is on you out of combat.", c.name)
        return
      end
      if next(c.ids) then return end -- seen on you meanwhile
      for _, found in ipairs(ids) do c.ids[found] = true end
      c.guessed = #ids > 1 or nil -- several spells share the name: the real buff's ID replaces them once seen
      RL:Print("Watch: found %s (%d spell IDs). Its icon shows from now on.", c.name, #ids)
      W:BuildProcs()
      if W.RefreshConfig then W:RefreshConfig() end
    end)
  end
end

function W:RemoveProc(key)
  local list = db().customProcs
  for i = #list, 1, -1 do
    if list[i].key == key then table.remove(list, i) end
  end
  procSettings(key).on = false
  self:BuildProcs()
  db().procs[key] = nil
end

-- Every spell ID with this name, read in the background a slice per frame (paused in combat), so a proc added
-- by name works without waiting for it to proc. done(ids) gets a list.
W.SCAN_MAX, W.SCAN_STEP = 1400000, 20000
function W:ScanName(name, done)
  local want = name:lower()
  local found, id = {}, 1
  local GetName = C_Spell and C_Spell.GetSpellName
  if not GetName then return done(found) end
  local function step()
    if InCombatLockdown() or W.inCombat then return C_Timer.After(1, step) end
    local last = math.min(W.SCAN_MAX, id + W.SCAN_STEP - 1)
    pcall(function()
      for i = id, last do
        local n = GetName(i)
        if n and n:lower() == want then found[#found + 1] = i end
      end
    end)
    id = last + 1
    if id > W.SCAN_MAX then return done(found) end
    C_Timer.After(0, step)
  end
  step()
end

-- Out of combat: finds the IDs of procs added by name among your buffs. True if it learned one.
function W:LearnProcs()
  if InCombatLockdown() or W.inCombat then return false end
  local waiting = false
  for _, c in ipairs(db().customProcs) do
    if not next(c.ids) or c.guessed then waiting = true end
  end
  if not waiting then return false end
  local buffs = Compat.GetPlayerBuffs()
  if not buffs then return false end
  local learned = false
  for _, c in ipairs(db().customProcs) do
    if not next(c.ids) or c.guessed then
      for _, b in ipairs(buffs) do
        if str(b.name) and b.name:lower() == c.name:lower() and num(b.spellId) then
          if c.guessed then c.ids, c.guessed = {}, nil end
          c.ids[b.spellId] = true
          c.name = b.name
          learned = true
          RL:Print("Watch: learned %s (buff %d). Its icon shows from now on.", b.name, b.spellId)
        end
      end
    end
  end
  if learned then
    self:BuildProcs()
    if self.RefreshConfig then self:RefreshConfig() end
  end
  return learned
end

local procRow
-- The row the proc icons sit in, above the spell icons. Made once.
local function procArea()
  if procRow then return procRow end
  if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer") end
  procRow = CreateFrame("Frame", nil, UIParent)
  procRow:SetSize(40, 40)
  procRow.ph = {} -- dim stand-ins shown while "Move icons" is on
  return procRow
end

local function placeProcRow()
  if not (procRow and bar) then return end
  procRow:ClearAllPoints()
  procRow:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 22)
end

local function placeProcButton(button, index)
  local size = db().size or 40
  button:ClearAllPoints()
  button:SetSize(size, size)
  button:SetPoint("LEFT", procRow, "LEFT", (index - 1) * (size + SPACING), 0)
end

local function idSet(list)
  local set = {}
  for _, id in ipairs(list) do set[id] = 1 end
  return set
end

-- The proc's icon, drawn into the game's button: art, time left, stacks, a pulsing gold ring.
local function styleProc(p, index)
  return function(button)
    W.procButtons[p.key] = button
    pcall(function()
      button:EnableMouse(false)
      placeProcButton(button, index)
      local art = button:CreateTexture(nil, "ARTWORK")
      art:SetAllPoints()
      art:SetTexture(spellIcon(p.buffs[1]))
      art:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end)
    addAuraInfo(button, button, 0)
    pcall(function()
      local ring = CreateFrame("Frame", nil, button)
      ring:SetAllPoints()
      ring:SetFrameLevel(button:GetFrameLevel() + 2)
      addRing(ring, "OVERLAY", 1, 0.82, 0.3, 3)
      local pulse = makePulse(ring)
      if not pcall(button.AddAuraShownAnimation, button, pulse) then pcall(pulse.Play, pulse) end
    end)
  end
end

-- A gold ring over an action button, drawn by the game while the proc is up.
local function styleProcRing(actionButton)
  return function(button)
    pcall(function()
      button:EnableMouse(false)
      button:ClearAllPoints()
      button:SetAllPoints(actionButton)
      button:SetFrameLevel(actionButton:GetFrameLevel() + 8)
      local ring = CreateFrame("Frame", nil, button)
      ring:SetAllPoints()
      addRing(ring, "OVERLAY", 1, 0.82, 0.3, BAR_PAD)
      local pulse = makePulse(ring)
      if not pcall(button.AddAuraShownAnimation, button, pulse) then pcall(pulse.Play, pulse) end
    end)
    pcall(button.SetHitRectInsets, button, 1000, 1000, 1000, 1000)
  end
end

-- Turns a slot on (making it the first time) or off. Making needs no combat; switching works any time.
-- Turns a proc slot on (making it the first time) or off. One container per slot, set up in the same order as
-- the "Out" covers, which work in game: the slot and its filter first, then the unit. A container given a unit
-- before any slot showed every buff. Out of combat only.
local function setSlot(key, on, ids, init)
  local slot = W.procSlots[key]
  if on and not slot then
    local box
    local ok = pcall(function()
      box = CreateFrame("AuraContainer", nil, procArea(), "CustomAuraContainerTemplate")
      box:SetAllPoints(procArea())
      pcall(box.EnableMouse, box, false)
      box:AddAuraSlot("PROC", "HELPFUL|PLAYER", { -- the filter the working "Out" covers use
        sortMethod = 0, sortDirection = 0,
        candidateFilters = { includeSpellIDs = ids },
        initializeFrame = init,
      })
      box:SetUnit("player")
      box:SetShown(true)
      box:SetEnabled(true)
    end)
    if not ok then
      if box then pcall(box.Hide, box) end
      if not W.procWarned then
        W.procWarned = true
        RL:Print("Watch: couldn't set up proc icons on this client.")
      end
      return
    end
    W.procSlots[key] = { box = box, on = true }
    return
  end
  if slot and slot.on ~= on then
    slot.on = on
    pcall(slot.box.SetEnabled, slot.box, on)
    pcall(slot.box.SetShown, slot.box, on)
  end
end

-- While "Move icons" is on: dim icons where the ticked procs will show.
function W:ProcPlaceholders()
  if not procRow then return end
  local size = db().size or 40
  local show = not db().locked
  local i = 0
  for _, p in ipairs(procList()) do
    if show and procSettings(p.key).on and #p.buffs > 0 then
      i = i + 1
      local t = procRow.ph[i]
      if not t then t = procRow:CreateTexture(nil, "BACKGROUND"); procRow.ph[i] = t end
      t:SetTexture(spellIcon(p.buffs[1]))
      t:SetDesaturated(true)
      t:SetAlpha(0.5)
      t:SetSize(size, size)
      t:ClearAllPoints()
      t:SetPoint("LEFT", procRow, "LEFT", (i - 1) * (size + SPACING), 0)
      t:Show()
    end
  end
  for j = i + 1, #procRow.ph do procRow.ph[j]:Hide() end
end

-- Puts every ticked proc of this class on screen, and its rings on the action bars. Out of combat only.
function W:BuildProcs()
  if not RL.charDB or not W.class then return end
  if InCombatLockdown() then self.procsPending = true; return end
  self.procsPending = false
  local list = procList()
  local any = false
  for _, p in ipairs(list) do if procSettings(p.key).on then any = true end end
  if not any and not procRow then return end
  procArea()
  placeProcRow()
  local index = 0
  local wantRing = {}
  for _, p in ipairs(list) do
    local s = procSettings(p.key)
    if s.on and #p.buffs > 0 then
      index = index + 1
      if W.procButtons[p.key] then pcall(placeProcButton, W.procButtons[p.key], index) end
      setSlot("P:" .. p.key, true, idSet(p.buffs), styleProc(p, index))
      if s.bars and p.use then
        local names = {}
        for _, id in ipairs(p.use) do local n = spellName(id); if n then names[n] = true end end
        for _, prefix in ipairs(BARS) do
          for i = 1, 12 do
            local button = _G[prefix .. i]
            local slot = button and slotOf(button)
            if slot then
              local ok, kind, id = pcall(GetActionInfo, slot)
              if ok and not secret(kind) and kind == "spell" and num(id) and names[spellName(id) or ""] then
                local key = "B:" .. p.key .. ":" .. prefix .. i
                wantRing[key] = true
                setSlot(key, true, idSet(p.buffs), styleProcRing(button))
              end
            end
          end
        end
      end
    else
      setSlot("P:" .. p.key, false)
    end
  end
  for key, slot in pairs(W.procSlots) do
    if key:sub(1, 2) == "B:" and slot.on and not wantRing[key] then setSlot(key, false) end
  end
  self:ProcPlaceholders()
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
function W:OnLogin()
  local _, class = UnitClass("player")
  W.class = str(class) and class or nil
  W.inCombat = InCombatLockdown() and true or false
  self:Rebuild()
  self:BuildProcs()
  for _, c in ipairs(db().customProcs) do
    c.scanning = nil -- left over from a reload mid-scan
    self:FindProcIDs(c)
  end
end

local rebuildQueued
local function queueRebuild()
  if rebuildQueued or not RL.charDB or not W.class then return end
  rebuildQueued = true
  C_Timer.After(0.5, function()
    rebuildQueued = false
    W:Rebuild()
  end)
end

local scanQueued
local function queueScan()
  if scanQueued or not bar then return end
  scanQueued = true
  C_Timer.After(0.2, function()
    scanQueued = false
    W:ScanBars()
    W:BuildProcs()
  end)
end

RL:On("SPELLS_CHANGED", function() W.book = nil; queueRebuild() end)
for _, e in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED" }) do
  RL:On(e, queueRebuild)
end
RL:On("SPELL_UPDATE_COOLDOWN", function() if bar then W:Sweep() end end)
RL:On("PLAYER_REGEN_DISABLED", function()
  W.inCombat = true
  if bar then W:Layout() end
end)
RL:On("PLAYER_REGEN_ENABLED", function()
  W.inCombat = false
  if not bar then return end
  if W.coversPending then
    W.coversPending = false
    for _, e in ipairs(W.active) do coverIcon(e) end
  end
  if W.barsPending then W:ScanBars() end
  if W.procsPending then W:BuildProcs() end
  C_Timer.After(0.6, function() W:LearnProcs() end)
  W:Layout()
  C_Timer.After(0.5, function() W:LearnAuras() end)
end)
RL:On("GROUP_ROSTER_UPDATE", function()
  if not bar then return end
  updateNames()
  W:Layout()
end)
RL:On("UNIT_PET", updateNames)
local learnQueued
RL:On("UNIT_AURA", function(unit)
  if learnQueued or W.inCombat or not RL.charDB or not str(unit) or unit ~= "player" then return end
  for _, c in ipairs(RL.charDB.watch.customProcs) do
    if not next(c.ids) or c.guessed then
      learnQueued = true
      C_Timer.After(0.3, function() learnQueued = false; W:LearnProcs() end)
      return
    end
  end
end)
RL:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if not bar or not num(spellID) or not str(unit) or unit ~= "player" then return end
  local n = spellName(spellID)
  for _, e in ipairs(W.active) do
    if e.s.cover and n and n == e.name then C_Timer.After(0.5, function() W:LearnAuras() end) end
  end
end)
for _, e in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "PLAYER_ENTERING_WORLD" }) do
  RL:On(e, queueScan)
end

-- ---------------------------------------------------------------------------
-- Settings window: /rq watch
-- ---------------------------------------------------------------------------
local ROWS, ROW_H = 10, 26
local mode = "cd" -- the settings window shows "cd" (spells) or "procs"
local COL = { on = 192, icon = 228, glow = 252, bars = 374, sound = 410, text = 446, out = 482, del = 510 }
local panel

local function cycle(list, cur)
  for i, v in ipairs(list) do
    if v == cur then return list[i + 1] or list[1] end
  end
  return list[1]
end

local function spellTip(owner, e)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  local ok = GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, e.cast and num(e.cast) and e.cast or e.key)
  if not ok then GameTooltip:AddLine(e.name or ("Spell " .. e.key)) end
  if not e.known then GameTooltip:AddLine("You don't know this spell (or this rank) on this character.", 1, 0.5, 0.4, true) end
  GameTooltip:AddLine("Spell ID " .. tostring(e.key), 0.6, 0.64, 0.73)
  GameTooltip:Show()
end

local function buildRow(i)
  local T = RL.Theme
  local r = CreateFrame("Frame", nil, panel)
  r:SetSize(520, ROW_H)
  r:SetPoint("TOPLEFT", 14, -116 - (i - 1) * ROW_H)
  if i % 2 == 0 then
    local band = r:CreateTexture(nil, "BACKGROUND")
    band:SetTexture(T.WHITE)
    band:SetVertexColor(1, 1, 1, 0.03)
    band:SetAllPoints()
  end
  r.hit = CreateFrame("Frame", nil, r)
  r.hit:SetPoint("LEFT", 0, 0)
  r.hit:SetSize(180, ROW_H)
  r.hit:EnableMouse(true)
  r.hit:SetScript("OnEnter", function(self) if r.e then spellTip(self, r.e) end end)
  r.hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(20, 20)
  r.icon:SetPoint("LEFT", 4, 0)
  r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  r.name = T.Text(r, 12, "silver")
  r.name:SetPoint("LEFT", 30, 0)
  r.name:SetWidth(150)
  r.name:SetWordWrap(false)

  local function check(key, x, after)
    local cb = T.Check(r, nil,
      function() return r.e and r.e.s[key] end,
      function(v)
        if not r.e then return end
        r.e.s[key] = v
        if r.e.proc then W:BuildProcs(); W:RefreshConfig(); return end
        if after then after(r.e, v) end
        W:Rebuild()
      end)
    cb:SetPoint("CENTER", r, "LEFT", x, 0)
    return cb
  end
  r.on = check("on", COL.on)
  r.icon2 = check("icon", COL.icon, function(e, v)
    if not v and not e.s.bars then e.s.bars = true end -- without either it would show nowhere
  end)
  r.bars = check("bars", COL.bars)
  r.sound = check("sound", COL.sound)
  r.text = check("text", COL.text)
  r.out = check("cover", COL.out, function(_, v)
    -- Covers can't be taken down once the game owns them, and action-bar rings get theirs when made.
    RL:Print(v and "\"Out\": on for the icon now; on the action bars after /reload."
      or "\"Out\" turns fully off after /reload.")
  end)
  -- Left-click: next style, right-click: the one before. The spell's icon shows it at once.
  r.glow = T.Button(r, "", 104, 20, function(_, button)
    if not r.e then return end
    local list = W.GLOWS
    if button == "RightButton" then
      local rev = {}
      for i = #list, 1, -1 do rev[#rev + 1] = list[i] end
      list = rev
    end
    r.e.s.glow = cycle(list, r.e.s.glow)
    if not r.e.s.on then r.e.s.on = true end
    W:Rebuild()
    W:Test(r.e.key, 3)
  end)
  r.glow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.glow:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Glow style")
    GameTooltip:AddLine("Click: next style. Right-click: the one before.", 0.9, 0.9, 0.9, true)
    GameTooltip:AddLine("The spell's icon shows it for 3 seconds.", 0.9, 0.9, 0.9, true)
    GameTooltip:Show()
  end)
  r.glow:HookScript("OnLeave", function() GameTooltip:Hide() end)
  r.glow:SetPoint("LEFT", r, "LEFT", COL.glow, 0)
  r.del = T.CloseButton(r, function()
    if r.e and r.e.proc then W:RemoveProc(r.e.key); W:RefreshConfig()
    elseif r.e then W:Remove(r.e.key) end
  end)
  r.del:SetPoint("CENTER", r, "LEFT", COL.del, 0)
  return r
end

local heads = {} -- column headers that only the spells list has
local function header(text, x, spellsOnly)
  local h = RL.Theme.Text(panel, 11, "muted")
  h:SetPoint("CENTER", panel, "TOPLEFT", 14 + x, -102)
  h:SetJustifyH("CENTER")
  h:SetText(text)
  if spellsOnly then heads[#heads + 1] = h end
  return h
end

local function addFromBox()
  local text = panel.box:GetText() or ""
  if mode == "procs" then
    local c = W:AddProc(text)
    if not c then
      RL:Print("No spell %s. Type the buff's name, or its spell ID (/rq buffs lists your buffs with IDs).", text)
    elseif not next(c.ids) then
      panel.box:SetText("")
      RL:Print("Watching %s. Its icon starts working once it's on you out of combat (the addon learns its ID then).", c.name)
    else
      panel.box:SetText("")
      RL:Print("Watching the proc %s.", c.name)
    end
    W:RefreshConfig()
    return
  end
  local id = W:Find(text)
  if id then
    W:Add(id)
    panel.box:SetText("")
    RL:Print("Watching %s.", spellName(id) or ("spell " .. id))
  else
    RL:Print("No spell \"%s\". Type its exact name or its spell ID.", text)
  end
end

local function buildPanel()
  local T = RL.Theme
  panel = CreateFrame("Frame", "NemuxWatchConfig", UIParent, "BackdropTemplate")
  T.Panel(panel, T.c.bg)
  panel:SetSize(548, 486)
  panel:SetPoint("CENTER")
  panel:SetFrameStrata("DIALOG")
  panel:SetClampedToScreen(true)
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", panel.StartMoving)
  panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
  tinsert(UISpecialFrames, "NemuxWatchConfig")

  local title = T.Text(panel, 18, "silver", T.TITLE_FONT)
  title:SetPoint("TOPLEFT", 14, -12)
  title:SetText("Spell watch")
  panel.sub = T.Text(panel, 11, "muted")
  panel.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
  local close = T.CloseButton(panel, function() panel:Hide() end)
  close:SetPoint("TOPRIGHT", -8, -8)
  -- Two lists: spells (cooldowns) and procs.
  panel.procBtn = T.Button(panel, "Procs", 70, 20, function() mode = "procs"; panel.offset = 0; W:RefreshConfig() end)
  panel.procBtn:SetPoint("TOPRIGHT", -40, -12)
  panel.cdBtn = T.Button(panel, "Cooldowns", 90, 20, function() mode = "cd"; panel.offset = 0; W:RefreshConfig() end)
  panel.cdBtn:SetPoint("RIGHT", panel.procBtn, "LEFT", -4, 0)

  panel.showBtn = T.Button(panel, "", 150, 22, function()
    db().show = cycle(W.SHOW, db().show)
    W:Layout()
    W:RefreshConfig()
  end)
  panel.showBtn:SetPoint("TOPLEFT", 14, -58)
  panel.lock = T.Check(panel, "Move icons", function() return not db().locked end, function(v) W:SetLocked(not v) end)
  panel.lock:SetPoint("LEFT", panel.showBtn, "RIGHT", 14, 0)
  panel.only = T.Check(panel, "Only when ready", function() return db().onlyReady end,
    function(v) db().onlyReady = v; W:Layout() end)
  panel.only:SetPoint("LEFT", panel.lock, "RIGHT", 100, 0)
  local sizeLabel = T.Text(panel, 12, "silver")
  sizeLabel:SetPoint("LEFT", panel.only, "RIGHT", 124, 0)
  sizeLabel:SetText("Size")
  panel.size = T.Stepper(panel, function() return db().size end,
    function(v) db().size = v; W:Layout(); W:BuildProcs() end, 24, 72, 4, nil, 70)
  panel.size:SetPoint("LEFT", sizeLabel, "RIGHT", 8, 0)

  panel.spellHead = header("Spell", 60); header("On", COL.on); header("Icon", COL.icon, true); header("Glow", COL.glow + 52, true); header("Bars", COL.bars)
  header("Sound", COL.sound, true); header("Text", COL.text, true); header("Out", COL.out, true)

  panel.rows = {}
  for i = 1, ROWS do panel.rows[i] = buildRow(i) end
  panel.offset = 0
  panel:EnableMouseWheel(true)
  panel:SetScript("OnMouseWheel", function(_, delta)
    panel.offset = math.max(0, panel.offset - delta)
    W:RefreshConfig()
  end)
  panel.more = T.Text(panel, 10, "muted")
  panel.more:SetPoint("TOPRIGHT", -16, -116 - ROWS * ROW_H - 6)
  panel.empty = T.Text(panel, 12, "muted")
  panel.empty:SetPoint("TOPLEFT", 18, -124)
  panel.empty:SetWidth(500)

  panel.box = T.SearchBox(panel, 240, "Spell name or ID", nil)
  panel.box:SetPoint("BOTTOMLEFT", 14, 56)
  panel.box:SetScript("OnEnterPressed", function(self) addFromBox(); self:ClearFocus() end)
  panel.add = T.Button(panel, "Add", 70, 22, addFromBox)
  panel.add:SetPoint("LEFT", panel.box, "RIGHT", 8, 0)
  panel.test = T.Button(panel, "Test all", 100, 22, function() W:Test() end)
  panel.test:SetPoint("LEFT", panel.add, "RIGHT", 8, 0)

  panel.help = T.Text(panel, 10, "muted")
  panel.help:SetPoint("BOTTOMLEFT", 14, 14)
  panel.help:SetWidth(520)
end

local HELP = {
  cd = "Icon: an icon of its own (untick it to have only the action-bar glow). Bars: glow on the spell's action"
    .. " buttons. Out: no glow while your buff from it is on someone (Prayer of Mending). Scroll for more.",
  procs = "The game draws a proc's icon while the buff is on you, in combat too. Bars: a gold ring on the spell it's"
    .. " for. Missing one? Add its buff by name or ID. Proc icons sit above your spell icons (Move icons moves both).",
}
local SUB = {
  cd = "Icons that glow when a spell is ready. Your spells with a cooldown are listed; add any other below.",
  procs = "Icons for procs: buffs that say \"cast this now\". Tick the ones you want.",
}

function W:RefreshConfig()
  if not panel or not panel:IsShown() then return end
  local T = RL.Theme
  panel.showBtn:SetLabel("Show: " .. (W.SHOW_LABEL[db().show] or "?"))
  panel.lock:Refresh()
  panel.only:Refresh()
  panel.size:Refresh()
  local procs = mode == "procs"
  panel.cdBtn:SetActive(not procs)
  panel.procBtn:SetActive(procs)
  panel.sub:SetText(SUB[mode])
  panel.help:SetText(HELP[mode])
  panel.spellHead:SetText(procs and "Proc" or "Spell")
  for _, h in ipairs(heads) do h:SetShown(not procs) end
  panel.test:SetShown(not procs)
  panel.box.hint:SetText(procs and "Buff name or ID" or "Spell name or ID")
  local list = procs and self:ProcEntries() or self:Entries()
  panel.offset = math.max(0, math.min(panel.offset, #list - ROWS))
  for i, r in ipairs(panel.rows) do
    local e = list[i + panel.offset]
    r.e = e
    r:SetShown(e ~= nil)
    if e then
      r.icon:SetTexture(e.icon)
      r.icon:SetDesaturated(not e.known)
      local label = e.name or ("Spell " .. e.key)
      if not e.known then label = T.Color(label, "muted") .. T.Color("  not learned", "muted") end
      r.name:SetText(label)
      for _, k in ipairs({ "on", "icon2", "bars", "sound", "text", "out" }) do r[k]:Refresh() end
      for _, k in ipairs({ "icon2", "sound", "text", "out", "glow" }) do r[k]:SetShown(not procs) end
      r.bars:SetShown(not procs or e.proc.use ~= nil)
      r.glow:SetLabel("< " .. (W.GLOW_LABEL[e.s.glow] or "?") .. " >")
      r.del:SetShown(e.custom == true)
      if e.pending then r.name:SetText(e.name .. T.Color("  not seen yet", "muted")) end
    end
  end
  panel.more:SetText(#list > ROWS and string.format("%d-%d of %d", panel.offset + 1, math.min(#list, panel.offset + ROWS), #list) or "")
  panel.empty:SetShown(#list == 0)
  panel.empty:SetText(procs and "No procs known for your class yet." or "No suggestions for your class yet. Add any spell by name or ID below.")
end

function W:ToggleConfig()
  if not panel then buildPanel() end
  panel:SetShown(not panel:IsShown())
  self:RefreshConfig()
end

function W:ShowConfig()
  if not panel then buildPanel() end
  panel:Show()
  self:RefreshConfig()
end
