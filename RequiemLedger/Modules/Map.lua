-- Map: guild mates with Nemux Ledger as dots on the world map.
-- Each client tells the guild where it is now and then; everyone draws the
-- others on their world map, coloured by class, with a tooltip.
-- On by default (it is a guild feature). /rq map turns the dots off, /rq map
-- share off stops telling others. Nothing is sent from dungeons, raids,
-- battlegrounds or arenas: the game has no map position there anyway.
--
-- Message: M|1|<ver>|<uiMapID>|<x>|<y>   x, y in thousandths of the map, to GUILD

local _, RL = ...
local Map = RL:NewModule("Map")
RL.Map = Map

local Compat = RL.Compat
local PROTO = "1"
local TICK = 5         -- how often my position is looked at
local MOVED_EVERY = 10 -- the fastest a moving player sends
local IDLE_EVERY = 90  -- a player standing still still says so
local STALE = 240      -- a dot this old is dropped
local PIN_SIZE, PIN_SIZE_CONT = 14, 10 -- zone map, continent map
local CONTINENT = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2

Map.pos = {} -- [Name-Realm] = { map, x, y, at }

local function num(v) return type(v) == "number" and not Compat.IsSecret(v) end

-- ---------------------------------------------------------------------------
-- My position
-- ---------------------------------------------------------------------------
-- uiMapID, x, y (0-1), or nil where the game gives none (instances) or hides it.
function Map.MyPosition()
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
  local _, kind = GetInstanceInfo()
  if kind and kind ~= "none" then return nil end
  local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
  if not (ok and num(mapID)) then return nil end
  local ok2, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
  if not (ok2 and pos and pos.GetXY) then return nil end
  local ok3, x, y = pcall(pos.GetXY, pos)
  if not (ok3 and num(x) and num(y)) or (x == 0 and y == 0) or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
  return mapID, x, y
end

local last = { at = -1000 } -- what I sent last

local asked = false -- "where is everyone?" sent once after login

function Map:Tick()
  local cfg = RL.charDB.map
  if not (cfg.share and IsInGuild()) or RL.demo then return end
  local mapID, x, y = Map.MyPosition()
  if not mapID then return end
  local now = GetTime()
  local moved = mapID ~= last.map or math.abs(x - (last.x or 0)) > 0.003 or math.abs(y - (last.y or 0)) > 0.003
  local since = now - last.at
  if (moved and since >= MOVED_EVERY) or since >= IDLE_EVERY then
    -- Straight out, not through the queue: after login the queue holds the
    -- recipe sync, and a position behind it would be minutes late.
    local msg = table.concat({ "M", PROTO, RL.version, mapID, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5) }, "|")
    if RL.Guild.Send(msg, "GUILD") then last = { map = mapID, x = x, y = y, at = now } end
    RL:Debug("Map: sent my position, map %d", mapID)
  end
  if not asked then
    -- Map 0 = "tell me where you are": guild mates answer on their next tick
    -- (0.9.0 drops it as invalid, harmlessly).
    asked = RL.Guild.Send(table.concat({ "M", PROTO, RL.version, 0, 0, 0 }, "|"), "GUILD") and true or false
  end
end

-- ---------------------------------------------------------------------------
-- Their positions
-- ---------------------------------------------------------------------------
function Map.OnMessage(who, _, channel, msg)
  local proto, version, mapID, x, y = msg:match("^M|(%d+)|(%d+%.%d+%.%d+)|(%d+)|(%d+)|(%d+)$")
  if proto ~= PROTO or channel ~= "GUILD" then return nil end
  mapID, x, y = tonumber(mapID), tonumber(x), tonumber(y)
  if mapID > 100000 or x > 1000 or y > 1000 then return nil end
  if RL.Guild:IsMe(who) then return version end
  if mapID == 0 then last.at = -1000; return version end -- they asked: answer on my next tick
  Map:Put(who, mapID, x / 1000, y / 1000)
  RL:Debug("Map: %s at map %d (%d, %d)", RL.Guild.Short(who), mapID, x / 10, y / 10)
  if Map.Refresh then Map:Refresh() end
  return version
end

-- Stores a guild mate's position. at: GetTime() it was heard (default now).
function Map:Put(who, mapID, x, y, at)
  local p = { map = mapID, x = x, y = y, at = at or GetTime() }
  -- Where that is in the world, worked out once, to place it on other maps.
  if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
    local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if ok and cont and world then p.cont, p.world = cont, world end
  end
  self.pos[who] = p
  return p
end

-- Dots for one map: { { key, x, y, row, at } } in that map's coordinates.
function Map:DotsFor(shownMap)
  local out, now = {}, GetTime()
  for who, p in pairs(self.pos) do
    if now - p.at > STALE then
      self.pos[who] = nil
    else
      local row = RL.Guild.byName[who]
      -- In my group: the game shows them already.
      local grouped = RL.Assign and RL.Assign.GroupUnit and RL.Assign.GroupUnit(who)
      local x, y
      if row and not grouped then x, y = self.Translate(p, shownMap) end
      if x then out[#out + 1] = { key = who, x = x, y = y, row = row, at = p.at } end
    end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- A position (p.map, p.x, p.y, p.cont, p.world) placed on another map (a zone on its continent, and so on).
function Map.Translate(p, toMap)
  if p.map == toMap then return p.x, p.y end
  if not (p.cont and p.world and C_Map and C_Map.GetMapPosFromWorldPos) then return nil end
  local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, p.cont, p.world, toMap)
  if not (ok2 and pos and pos.GetXY) then return nil end
  local ok3, tx, ty = pcall(pos.GetXY, pos)
  if not (ok3 and num(tx) and num(ty)) or tx < 0 or tx > 1 or ty < 0 or ty > 1 then return nil end
  return tx, ty
end

-- ---------------------------------------------------------------------------
-- Dots on the world map
-- ---------------------------------------------------------------------------
local pins, driver = {}, nil

local function canvas()
  local wm = _G.WorldMapFrame
  local sc = wm and wm.ScrollContainer
  return wm, sc, sc and sc.Child
end

local function pinTooltip(self)
  local d = self.dot
  if not d then return end
  local T = RL.Theme
  local m = T.c.muted
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(T.ClassColored(d.row.short or RL.Guild.Short(d.key), d.row.classFile))
  GameTooltip:AddLine(string.format("Level %s %s", tostring(d.row.level or "?"), d.row.className or ""), m[1], m[2], m[3])
  if d.row.zone and d.row.zone ~= "" then GameTooltip:AddLine(d.row.zone, m[1], m[2], m[3]) end
  local ago = math.floor(GetTime() - d.at)
  GameTooltip:AddLine(ago < 30 and "Here now" or ("Seen " .. ago .. " s ago"), m[1], m[2], m[3])
  GameTooltip:Show()
end

local function hasAtlas(name)
  if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
  local ok, info = pcall(C_Texture.GetAtlasInfo, name)
  return ok and info ~= nil
end

local function pinFor(i, child)
  local p = pins[i]
  if p then return p end
  p = CreateFrame("Button", nil, child)
  p:SetSize(PIN_SIZE, PIN_SIZE)
  p.tex = p:CreateTexture(nil, "OVERLAY", nil, 2)
  if p.tex.SetAtlas and hasAtlas("PlayerPartyBlip") then
    -- The game's own group-member dot, tinted in the class colour.
    p.tex:SetAllPoints()
    p.tex:SetAtlas("PlayerPartyBlip")
  else
    -- No such atlas: a dot drawn from a white square with a dark rim.
    p.ring = p:CreateTexture(nil, "OVERLAY", nil, 1)
    p.ring:SetAllPoints()
    p.ring:SetTexture(RL.Theme.WHITE)
    p.ring:SetVertexColor(0, 0, 0, 0.9)
    p.tex:SetPoint("TOPLEFT", 2, -2)
    p.tex:SetPoint("BOTTOMRIGHT", -2, 2)
    p.tex:SetTexture(RL.Theme.WHITE)
    for _, t in ipairs({ p.ring, p.tex }) do
      if t.SetMask then pcall(t.SetMask, t, "Interface\\CharacterFrame\\TempPortraitAlphaMask") end
    end
  end
  p:SetScript("OnEnter", pinTooltip)
  p:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pins[i] = p
  return p
end

-- The map's own pins sit at about frame level 2000 and up (the explored-area
-- layer included); a dot below them is drawn but hidden under the map.
-- So: well above the exploration layer, whose level is only read.
local explorePin
local function pinLevel(wm, child)
  if not explorePin and type(wm.dataProviders) == "table" then
    for dp in pairs(wm.dataProviders) do
      local pin = type(dp) == "table" and dp.pin
      if type(pin) == "table" and pin.RefreshOverlays and pin.GetFrameLevel then explorePin = pin; break end
    end
  end
  local base = math.max(child:GetFrameLevel() or 0, explorePin and explorePin:GetFrameLevel() or 0, 2000)
  return math.min(base + 1000, 9000)
end

function Map:Refresh()
  local wm, sc, child = canvas()
  if not (wm and child and wm.IsShown and wm:IsShown()) then return end
  local dots, size = {}, PIN_SIZE
  if RL.charDB.map.show then
    local ok, shown = pcall(wm.GetMapID, wm)
    local info = ok and num(shown) and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(shown)
    -- Zone and continent maps; not the whole world or the cosmic view.
    if info and (info.mapType or 0) >= CONTINENT then
      dots = self:DotsFor(shown)
      if info.mapType == CONTINENT then size = PIN_SIZE_CONT end
    end
  end
  local w, h = child:GetWidth(), child:GetHeight()
  if not (num(w) and num(h) and w > 0 and h > 0) then dots = {} end -- the map is still being laid out
  local scale = 1
  if sc.GetCanvasScale then
    local ok, s = pcall(sc.GetCanvasScale, sc)
    if ok and num(s) and s > 0 then scale = math.max(0.1, s) end
  end
  local level = #dots > 0 and pinLevel(wm, child) or 0
  for i, d in ipairs(dots) do
    local p = pinFor(i, child)
    p.dot = d
    p:SetSize(size, size)
    p:SetScale(1 / scale)
    p:ClearAllPoints()
    p:SetPoint("CENTER", child, "TOPLEFT", d.x * w * scale, -d.y * h * scale)
    p:SetFrameLevel(level)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[d.row.classFile or ""]
    if c then p.tex:SetVertexColor(c.r, c.g, c.b) else p.tex:SetVertexColor(1, 1, 1) end
    p:Show()
  end
  for i = #dots + 1, #pins do pins[i]:Hide(); pins[i].dot = nil end
end

-- The world map exists from login on; dots follow it while it is open.
local function hookMap()
  local wm, _, child = canvas()
  if driver or not (wm and child) then return end
  driver = CreateFrame("Frame", nil, wm)
  driver:SetScript("OnShow", function() Map:Refresh() end)
  driver:SetScript("OnUpdate", function(self, elapsed)
    self.acc = (self.acc or 0) + elapsed
    if self.acc < 1 then return end
    self.acc = 0
    Map:Refresh()
  end)
  if hooksecurefunc then
    pcall(hooksecurefunc, wm, "OnMapChanged", function() Map:Refresh() end)
    if wm.OnCanvasScaleChanged then pcall(hooksecurefunc, wm, "OnCanvasScaleChanged", function() Map:Refresh() end) end
  end
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
function Map:SetShow(v)
  RL.charDB.map.show = v and true or false
  self:Refresh()
end

function Map:SetShare(v)
  RL.charDB.map.share = v and true or false
  if v then last.at = -1000; self:Tick() end
end

local function mapName(id)
  if C_Map and C_Map.GetMapInfo then
    local ok, info = pcall(C_Map.GetMapInfo, id)
    if ok and type(info) == "table" and type(info.name) == "string" then return info.name end
  end
  return "map " .. tostring(id)
end

-- /rq map: what is sent and what came in, to see where it stops.
function Map:Status()
  local T, cfg, now = RL.Theme, RL.charDB.map, GetTime()
  local function onoff(v) return v and T.Color("on", "ok") or T.Color("off", "bad") end
  RL:Print("Guild map: dots %s, sharing my position %s. /rq map on|off, /rq map share on|off", onoff(cfg.show), onoff(cfg.share))
  local mapID, x, y = Map.MyPosition()
  local sent = last.map and string.format("sent %d s ago", math.floor(now - last.at)) or "not sent yet"
  if mapID then
    RL:Print("  Me: %s (%d) %d, %d  ·  %s", mapName(mapID), mapID, math.floor(x * 100), math.floor(y * 100), sent)
  else
    RL:Print("  Me: the game gives no position here (instance or hidden)  ·  %s", sent)
  end
  local n = 0
  for who, p in pairs(self.pos) do
    local age = math.floor(now - p.at)
    if age <= STALE then
      n = n + 1
      local row = RL.Guild.byName[who]
      RL:Print("  %s: %s (%d) %d, %d  ·  %d s ago", T.ClassColored(RL.Guild.Short(who), row and row.classFile),
        mapName(p.map), p.map, math.floor(p.x * 100), math.floor(p.y * 100), math.max(0, age))
    end
  end
  if n == 0 then
    RL:Print("  No guild mate's position has come in yet. They need Nemux Ledger 0.9.0 or newer, outside instances.")
  end
  local wm = _G.WorldMapFrame
  if wm and wm.GetMapID then
    local ok, shown = pcall(wm.GetMapID, wm)
    if ok and num(shown) then
      RL:Print("  World map shows %s (%d): %d dot(s) fit on it. A city map only shows people in that city.",
        mapName(shown), shown, #self:DotsFor(shown))
    end
  end
  return n
end

function Map:Count()
  local n, now = 0, GetTime()
  for _, p in pairs(self.pos) do if now - p.at <= STALE then n = n + 1 end end
  return n
end

-- ---------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------
function Map:Init()
  RL.Guild.handlers.M = Map.OnMessage
end

local function loop()
  pcall(Map.Tick, Map)
  C_Timer.After(TICK, loop)
end

function Map:OnLogin()
  C_Timer.After(3, hookMap)
  C_Timer.After(15, loop)
end

RL:On("ADDON_LOADED", function(name)
  if name == "Blizzard_WorldMap" then C_Timer.After(0.5, hookMap) end
end)
