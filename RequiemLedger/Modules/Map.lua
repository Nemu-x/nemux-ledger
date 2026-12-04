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
local TICK = 10        -- how often my position is looked at
local MOVED_EVERY = 20 -- the fastest a moving player sends
local IDLE_EVERY = 120 -- a player standing still still says so
local STALE = 300      -- a dot this old is dropped
local PIN_SIZE = 14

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

function Map:Tick()
  local cfg = RL.charDB.map
  if not (cfg.share and IsInGuild()) or RL.demo then return end
  local mapID, x, y = Map.MyPosition()
  if not mapID then return end
  local now = GetTime()
  local moved = mapID ~= last.map or math.abs(x - (last.x or 0)) > 0.003 or math.abs(y - (last.y or 0)) > 0.003
  local since = now - last.at
  if (moved and since >= MOVED_EVERY) or since >= IDLE_EVERY then
    local msg = table.concat({ "M", PROTO, RL.version, mapID, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5) }, "|")
    if RL.Guild:Queue(msg, "GUILD") then last = { map = mapID, x = x, y = y, at = now } end
  end
end

-- ---------------------------------------------------------------------------
-- Their positions
-- ---------------------------------------------------------------------------
function Map.OnMessage(who, _, channel, msg)
  local proto, version, mapID, x, y = msg:match("^M|(%d+)|(%d+%.%d+%.%d+)|(%d+)|(%d+)|(%d+)$")
  if proto ~= PROTO or channel ~= "GUILD" then return nil end
  mapID, x, y = tonumber(mapID), tonumber(x), tonumber(y)
  if mapID < 1 or mapID > 100000 or x > 1000 or y > 1000 then return nil end
  if RL.Guild:IsMe(who) then return version end
  Map.pos[who] = { map = mapID, x = x / 1000, y = y / 1000, at = GetTime() }
  if Map.Refresh then Map:Refresh() end
  return version
end

-- Dots for one map: { { key, x, y, row, at } } in that map's coordinates.
function Map:DotsFor(shownMap)
  local out, now = {}, GetTime()
  for who, p in pairs(self.pos) do
    if now - p.at > STALE then
      self.pos[who] = nil
    else
      local row = RL.Guild.byName[who]
      local x, y = self.Translate(p.map, p.x, p.y, shownMap)
      if row and x then out[#out + 1] = { key = who, x = x, y = y, row = row, at = p.at } end
    end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- A point on one map, placed on another (a zone on its continent, and so on).
function Map.Translate(fromMap, x, y, toMap)
  if fromMap == toMap then return x, y end
  if not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
  local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, fromMap, CreateVector2D(x, y))
  if not (ok and cont and world) then return nil end
  local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, world, toMap)
  if not (ok2 and pos and pos.GetXY) then return nil end
  local tx, ty = pos:GetXY()
  if not (num(tx) and num(ty)) or tx < 0 or tx > 1 or ty < 0 or ty > 1 then return nil end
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

local function pinFor(i, child)
  local p = pins[i]
  if p then return p end
  p = CreateFrame("Button", nil, child)
  p:SetSize(PIN_SIZE, PIN_SIZE)
  p.tex = p:CreateTexture(nil, "OVERLAY")
  p.tex:SetAllPoints()
  p.tex:SetTexture("Interface\\WorldMap\\WorldMapPartyIcon")
  p:SetScript("OnEnter", pinTooltip)
  p:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pins[i] = p
  return p
end

function Map:Refresh()
  local wm, sc, child = canvas()
  if not (wm and child and wm.IsShown and wm:IsShown()) then return end
  local dots = {}
  if RL.charDB.map.show then
    local ok, shown = pcall(wm.GetMapID, wm)
    if ok and num(shown) then dots = self:DotsFor(shown) end
  end
  local w, h = child:GetWidth(), child:GetHeight()
  local scale = 1
  if sc.GetCanvasScale then
    local ok, s = pcall(sc.GetCanvasScale, sc)
    if ok and num(s) and s > 0 then scale = s end
  end
  for i, d in ipairs(dots) do
    local p = pinFor(i, child)
    p.dot = d
    p:SetScale(1 / scale)
    p:ClearAllPoints()
    p:SetPoint("CENTER", child, "TOPLEFT", d.x * w * scale, -d.y * h * scale)
    p:SetFrameLevel((child:GetFrameLevel() or 0) + 50)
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
  if hooksecurefunc then pcall(hooksecurefunc, wm, "OnMapChanged", function() Map:Refresh() end) end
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
