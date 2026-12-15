-- Main window (/rq): tabs Me, Guild, Boards, Feats, Loot, Deaths, Settings.
-- Panes are built on first open and refreshed only while visible.

local _, RL = ...
local UI = RL:NewModule("UI")
RL.UI = UI
local T = RL.Theme

local W, H = 640, 486
local win, tabs, panes, activeTab = nil, {}, {}, "me"

-- ---------------------------------------------------------------------------
-- Session XP tracker (for "XP per hour")
-- ---------------------------------------------------------------------------
local xp = { start = nil, gained = 0, last = nil, lastMax = nil }

local function xpUpdate()
  local P = RL.Compat.Plain
  local cur, max = P(UnitXP("player")), P(UnitXPMax("player"))
  if not (cur and max) then return end
  if xp.last then
    if cur >= xp.last then
      xp.gained = xp.gained + (cur - xp.last)
    else -- level up
      xp.gained = xp.gained + (xp.lastMax - xp.last) + cur
    end
  end
  xp.last, xp.lastMax = cur, max
end

RL:On("PLAYER_LOGIN", function()
  xp.start = GetTime()
  xp.last, xp.lastMax = UnitXP("player"), UnitXPMax("player")
end)
RL:On("PLAYER_XP_UPDATE", function(unit)
  if unit == "player" then xpUpdate(); UI:RefreshIfVisible("me") end
end)

-- ---------------------------------------------------------------------------
-- Small widget helpers
-- ---------------------------------------------------------------------------
local function SectionTitle(parent, text, width)
  return T.Section(parent, text, width or 290)
end

local function Button(parent, text, w, onClick)
  return T.Button(parent, text, w, 22, onClick)
end

local function Check(parent, label, get, set)
  return T.Check(parent, label, get, set)
end

local function timeAgo(ts)
  local d = GetServerTime() - (ts or 0)
  if d < 60 then return "just now" end
  if d < 3600 then return math.floor(d / 60) .. " min ago" end
  if d < 86400 then return math.floor(d / 3600) .. " h ago" end
  return math.floor(d / 86400) .. " d ago"
end

-- "now", "4m", "15h", "3d": for narrow columns.
local function shortAgo(ts)
  local d = GetServerTime() - (ts or 0)
  if d < 60 then return "now" end
  if d < 3600 then return math.floor(d / 60) .. "m" end
  if d < 86400 then return math.floor(d / 3600) .. "h" end
  return math.floor(d / 86400) .. "d"
end

local function commas(n)
  local s = tostring(math.floor(n or 0))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

-- ---------------------------------------------------------------------------
-- Me pane
-- ---------------------------------------------------------------------------
local SECONDARY_SKILL_LINES = { [185] = true, [129] = true, [356] = true } -- Cooking, First Aid, Fishing
local SECONDARY_NAMES = { Cooking = true, ["First Aid"] = true, Fishing = true }

local function readProfessions()
  local main, secondary = {}, {}
  for _, entry in ipairs(RL.Compat.MyProfessions()) do
    if SECONDARY_SKILL_LINES[entry.skillLine] or SECONDARY_NAMES[entry.name] then
      secondary[#secondary + 1] = entry
    else
      main[#main + 1] = entry
    end
  end
  return main, secondary
end

local function buildMe(p)
  -- Left: readiness list
  local title = SectionTitle(p, "Readiness")
  title:SetPoint("TOPLEFT", 4, -4)
  p.modeText = T.Text(p, 11, "muted")
  p.modeText:SetPoint("LEFT", title, "RIGHT", 8, -1)

  p.checkRows = {}
  local y = -28
  for i, check in ipairs(RL.Data.CHECKS) do
    local row = CreateFrame("Frame", nil, p, "BackdropTemplate")
    T.Panel(row, T.c.row, { 0, 0, 0, 0 })
    row:SetSize(300, 30)
    row:SetPoint("TOPLEFT", 0, y)
    row.icon = T.Icon(row, 24)
    row.icon:SetPoint("LEFT", 4, 0)
    row.name = T.Text(row, 12, "silver")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetText(check.name)
    row.status = T.Text(row, 11, "muted")
    row.status:SetPoint("RIGHT", -8, 0)
    row.status:SetJustifyH("RIGHT")
    row.check = check
    p.checkRows[i] = row
    y = y - 34
  end
  p.restrictedNote = T.Text(p, 10, "muted")
  p.restrictedNote:SetPoint("TOPLEFT", 4, y - 2)
  p.restrictedNote:SetWidth(296)
  p.restrictedNote:SetText("Buffs are hidden by the game in combat and some instances. They update afterwards.")

  -- Right: experience
  local xpTitle = SectionTitle(p, "Experience", 284)
  xpTitle:SetPoint("TOPLEFT", 324, -4)
  p.xpLines = {}
  for i = 1, 5 do
    local fs = T.Text(p, 12, "silver")
    fs:SetPoint("TOPLEFT", 324, -28 - (i - 1) * 18)
    fs:SetWidth(270)
    p.xpLines[i] = fs
  end

  -- Right: professions
  local profTitle = SectionTitle(p, "Professions", 284)
  profTitle:SetPoint("TOPLEFT", 324, -130)
  p.profBars = {}
  for i = 1, 2 do
    local bar = CreateFrame("StatusBar", nil, p, "BackdropTemplate")
    T.Panel(bar, { 0.03, 0.05, 0.1, 1 }, { 0, 0, 0, 1 })
    bar:SetStatusBarTexture(T.WHITE)
    bar:SetStatusBarColor(T.c.bronze[1], T.c.bronze[2], T.c.bronze[3], 0.9)
    T.OnTheme(function() bar:SetStatusBarColor(T.c.bronze[1], T.c.bronze[2], T.c.bronze[3], 0.9) end)
    bar:SetSize(270, 16)
    bar:SetPoint("TOPLEFT", 324, -156 - (i - 1) * 24)
    bar.text = T.Text(bar, 11, "silver")
    bar.text:SetPoint("LEFT", 6, 0)
    bar.value = T.Text(bar, 11, "silver")
    bar.value:SetPoint("RIGHT", -6, 0)
    bar:EnableMouse(true)
    bar:SetScript("OnMouseUp", function(self) UI.OpenProfession(self.entry) end)
    bar:SetScript("OnEnter", function(self) UI.ProfTooltip(self) end)
    bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p.profBars[i] = bar
  end
  p.secTitle = T.Text(p, 11, "muted")
  p.secTitle:SetPoint("TOPLEFT", 324, -210)
  p.secTitle:SetText("Secondary")
  p.secText = T.Text(p, 12, "silver")
  p.secText:SetPoint("TOPLEFT", 324, -226)
  p.secText:SetWidth(270)
  p.profEmpty = T.Text(p, 11, "muted")
  p.profEmpty:SetPoint("TOPLEFT", 324, -156)
  p.profEmpty:SetWidth(270)
  p.profEmpty:SetText("No professions learned yet.")

  -- Right: spell watch
  local watchTitle = SectionTitle(p, "Spell watch", 284)
  watchTitle:SetPoint("TOPLEFT", 324, -268)
  p.watchText = T.Text(p, 12, "silver")
  p.watchText:SetPoint("TOPLEFT", 324, -292)
  p.watchText:SetWidth(270)
  p.watchText:SetWordWrap(false)
  p.watchBtn = Button(p, "Watch cooldowns", 270, function() RL.Watch:ShowConfig() end)
  p.watchBtn:SetPoint("TOPLEFT", 324, -312)
end

local function refreshMe(p)
  local mode = RL.Context.mode
  p.modeText:SetText("· " .. mode)
  for _, row in ipairs(p.checkRows) do
    local res = RL.Readiness.results[row.check.id]
    if res then
      local text, key = RL.Readiness:StatusLine(res)
      row.status:SetText(text)
      T.SetColor(row.status, key)
      row.icon.tex:SetTexture(res.icon)
      row.icon:SetStatus(key == "muted" and "bronze" or key)
    else
      row.status:SetText("…")
    end
    row:SetAlpha(RL.Readiness:IsTracked(row.check.id, mode) and 1 or 0.55)
  end
  p.restrictedNote:SetShown(RL.Readiness.restricted)

  -- Experience
  local L = p.xpLines
  local P = RL.Compat.Plain
  local level = P(UnitLevel("player")) or "?"
  if RL.Context:IsMaxLevel() then
    L[1]:SetText("Level " .. level .. " · max level")
    for i = 2, 5 do L[i]:SetText("") end
  else
    local cur, max = P(UnitXP("player")) or 0, P(UnitXPMax("player")) or 0
    local pct = max > 0 and math.floor(cur / max * 100) or 0
    L[1]:SetText(string.format("Level %s · %d%%", tostring(level), pct))
    local rested = P(GetXPExhaustion()) or 0
    if rested > 0 and max > 0 then
      L[2]:SetText(string.format("Rested: %s of a level", T.Color(math.floor(rested / max * 100) .. "%", "info")))
    else
      L[2]:SetText("Rested: " .. T.Color("none", "muted"))
    end
    L[3]:SetText(RL.Context.resting and T.Color("Resting now", "ok") or T.Color("Not resting", "muted"))
    local elapsed = xp.start and (GetTime() - xp.start) or 0
    L[4]:SetText("This session: " .. commas(xp.gained) .. " XP")
    local perHour = elapsed > 300 and (xp.gained / elapsed * 3600) or nil
    L[5]:SetText("Per hour: " .. (perHour and commas(perHour) or T.Color("after 5 min", "muted")))
  end

  -- Professions
  local main, secondary = readProfessions()
  for i, bar in ipairs(p.profBars) do
    local e = main[i]
    bar.entry = e
    if e then
      bar:SetMinMaxValues(0, math.max(1, e.max))
      bar:SetValue(e.rank)
      bar.text:SetText(e.name)
      bar.value:SetText(e.rank .. " / " .. e.max)
      bar:Show()
    else
      bar:Hide()
    end
  end
  p.profEmpty:SetShown(#main == 0)
  local parts = {}
  for _, e in ipairs(secondary) do parts[#parts + 1] = e.name .. " " .. T.Color(e.rank, "silver") end
  p.secText:SetText(#parts > 0 and table.concat(parts, T.Color("  ·  ", "muted")) or T.Color("None", "muted"))

  -- Spell watch
  local names = {}
  for _, e in ipairs(RL.Watch.active or {}) do names[#names + 1] = e.name or tostring(e.key) end
  p.watchText:SetText(#names > 0 and table.concat(names, T.Color("  ·  ", "muted"))
    or T.Color("Icons that glow when a spell is ready. Pick yours:", "muted"))
end

-- ---------------------------------------------------------------------------
-- Deaths pane
-- ---------------------------------------------------------------------------
local function bigStat(p, label, x)
  local num = T.Text(p, 28, "silver", T.TITLE_FONT)
  num:SetPoint("TOPLEFT", x, -28)
  local lab = T.Text(p, 11, "muted")
  lab:SetPoint("TOPLEFT", num, "BOTTOMLEFT", 0, -2)
  lab:SetText(label)
  return num
end

local function buildDeaths(p)
  local title = SectionTitle(p, "My deaths")
  title:SetPoint("TOPLEFT", 4, -4)
  p.total = bigStat(p, "Total", 4)
  p.week = bigStat(p, "Last 7 days", 130)
  p.session = bigStat(p, "This session", 256)
  p.split = T.Text(p, 12, "silver")
  p.split:SetPoint("TOPLEFT", 4, -96)

  local recent = SectionTitle(p, "Recent")
  recent:SetPoint("TOPLEFT", 4, -126)
  p.rows = {}
  for i = 1, 8 do
    local when = T.Text(p, 11, "muted")
    when:SetPoint("TOPLEFT", 4, -150 - (i - 1) * 20)
    when:SetWidth(90)
    local where = T.Text(p, 12, "silver")
    where:SetPoint("LEFT", when, "RIGHT", 6, 0)
    where:SetWidth(480)
    p.rows[i] = { when = when, where = where }
  end
  p.empty = T.Text(p, 12, "muted")
  p.empty:SetPoint("TOPLEFT", 4, -150)
  p.empty:SetText("No deaths yet. Suspicious.")

  p.phrase = Check(p, "Funny phrase when I die",
    function() return RL.charDB.deaths.chatPhrase end,
    function(v) RL.charDB.deaths.chatPhrase = v end)
  p.phrase:SetPoint("BOTTOMLEFT", 4, 28)
  local preview = Button(p, "Preview a phrase", 140, function() RL.Deaths:Preview() end)
  preview:SetPoint("BOTTOMRIGHT", -4, 25)

  local note = T.Text(p, 10, "muted")
  note:SetPoint("BOTTOMLEFT", 4, 0)
  note:SetText("Counted since you installed Nemux Ledger. Guild mates with the addon see your deaths too.")
  p.guildAlerts = Check(p, "Guild deaths in chat",
    function() return RL.charDB.deaths.guildAlerts end,
    function(v) RL.charDB.deaths.guildAlerts = v end)
  p.guildAlerts:SetPoint("BOTTOMLEFT", 214, 28)
end

local WHERE_LABEL = { world = "Open world", party = "Dungeon", raid = "Raid", pvp = "PvP" }

local function refreshDeaths(p)
  local s = RL.Deaths:Stats()
  if not s then return end
  p.total:SetText(s.total)
  p.week:SetText(s.week)
  p.session:SetText(s.session)
  local b = s.byType
  p.split:SetText(string.format("Open world %s  ·  Dungeons %s  ·  Raids %s  ·  PvP %s",
    T.Color(b.world or 0, "silver"), T.Color(b.party or 0, "silver"), T.Color(b.raid or 0, "silver"), T.Color(b.pvp or 0, "silver")))
  for i, row in ipairs(p.rows) do
    local e = s.list[i]
    if e then
      row.when:SetText(timeAgo(e.ts))
      local where = (e.zone or "?") .. T.Color("  " .. (WHERE_LABEL[e.where] or ""), "muted")
      if e.boss then where = where .. T.Color("  · " .. e.boss, "bad") end
      row.where:SetText(where)
      row.when:Show(); row.where:Show()
    else
      row.when:Hide(); row.where:Hide()
    end
  end
  p.empty:SetShown(#s.list == 0)
  p.phrase:Refresh()
  p.guildAlerts:Refresh()
end

-- ---------------------------------------------------------------------------
-- Guild pane: roster from the game (no addon needed) + who runs the addon.
-- ---------------------------------------------------------------------------
local GUILD_ROWS = 14
local GCOL = { name = 8, level = 166, zone = 206, rank = 372, ledger = 482 }

local VIEW_FAIL = {
  combat = "Professions can't be opened in combat.",
  nowindow = "That profession has no window to open.",
  failed = "The game did not open that profession. They may need to be online.",
}

-- Click on a member in "Guild crafters": their recipe book from synced data
-- (works offline). Shift-click, or your own row: the game's profession window.
function UI.ViewMember(d)
  local shift = IsShiftKeyDown and IsShiftKeyDown()
  if not shift and not RL.Guild:IsMe(d.fullName or d.name) then
    local p = panes.profs
    if p then
      p.view, p.book, p.offset = "book", d, 0
      p.bookSel, p.bookOffset = nil, 0
      p.search:SetText("")
      UI:Refresh()
      return
    end
  end
  local ok, why = RL.ProfLinks:Open(d)
  if ok then
    if not RL.Guild:IsMe(d.fullName or d.name) then
      RL:Print("|cff97a3bbAsking the game for %s's %s...|r", RL.Guild.Short(d.name), RL.Recipes:LineName(d.skillID))
    end
    return
  end
  if why == "nolink" then
    RL:Print("%s has not shared %s yet: they need Nemux Ledger %s and to open that profession window once.",
      RL.Guild.Short(d.name), RL.Recipes:LineName(d.skillID), RL.version)
  else
    RL:Print(VIEW_FAIL[why] or VIEW_FAIL.failed)
  end
end

function UI.MemberTooltip(owner, d)
  local m, inf = T.c.muted, T.c.info
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine(RL.Guild.Short(d.name), T.c.silver[1], T.c.silver[2], T.c.silver[3])
  GameTooltip:AddLine(RL.Recipes:LineName(d.skillID), m[1], m[2], m[3])
  local how = RL.ProfLinks:HowToOpen(d)
  if how == "me" then
    GameTooltip:AddLine("Click: open your profession window", inf[1], inf[2], inf[3])
    GameTooltip:Show()
    return
  end
  local n, at = RL.Recipes:MemberCount(d.fullName or d.name, d.skillID)
  if n > 0 then
    GameTooltip:AddLine(string.format("Click: their %d recipes", n), inf[1], inf[2], inf[3])
    if at then GameTooltip:AddLine("Synced " .. timeAgo(at) .. " · works while they are offline", m[1], m[2], m[3]) end
  else
    GameTooltip:AddLine("No recipes synced yet. They need Nemux Ledger and to open this profession window once.", m[1], m[2], m[3], true)
  end
  if not RL.Guild:SavedProfession(d.fullName or d.name, d.skillID) then
    GameTooltip:AddLine("Skill \"?\": the game doesn't report it; only their Nemux Ledger can.", m[1], m[2], m[3], true)
  end
  if how then
    GameTooltip:AddLine("Shift-click: try the game's profession window (not always reliable)", m[1], m[2], m[3], true)
  end
  GameTooltip:Show()
end

-- Buttons a request row offers me: { { label, fn }, ... }
function UI.OrderActions(d)
  local Or = RL.Orders
  local o = RL.db.orders[d.id]
  if not o then return {} end
  local out = {}
  local s = o.status
  if s == "D" or s == "X" or s == "N" then
    if Or:IsMine(o) or Or:IsForMe(o) then out[1] = { "Hide", function() Or:Dismiss(o) end } end
  elseif Or:IsMine(o) then
    if s == "A" then out[#out + 1] = { "Got it", function() Or:Done(o) end } end
    out[#out + 1] = { "Cancel", function() Or:Cancel(o) end }
  elseif s == "O" and Or:CanCraft(o) then
    out[#out + 1] = { "Accept", function() Or:Accept(o) end }
    if Or:IsForMe(o) then out[#out + 1] = { "Decline", function() Or:Decline(o) end } end
  elseif s == "A" and Or:IsForMe(o) then
    out[#out + 1] = { "Done", function() Or:Done(o) end }
    out[#out + 1] = { "Decline", function() Or:Decline(o) end }
  end
  return out
end

local ORDER_COLOR = { O = "info", A = "warn", D = "ok", X = "muted", N = "muted" }
local ORDER_SECTION = { craft = "FOR YOU TO CRAFT", mine = "YOUR REQUESTS", guild = "OPEN IN THE GUILD", closed = "FINISHED" }
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_10"

-- Orders with a section line before each group.
local function orderList()
  local rows, out, counts = RL.Orders:Rows(), {}, {}
  local function sec(d)
    return (d.status == "D" or d.status == "X" or d.status == "N") and "closed" or d.role
  end
  for _, d in ipairs(rows) do local s = sec(d); counts[s] = (counts[s] or 0) + 1 end
  local last
  for _, d in ipairs(rows) do
    local s = sec(d)
    if s ~= last then
      out[#out + 1] = { section = s, count = counts[s] }
      last = s
    end
    out[#out + 1] = d
  end
  return out
end

-- Is this request waiting for me to do something?
local function orderWaitsOnMe(d)
  local Or = RL.Orders
  return (d.status == "O" and d.role == "craft") or (d.status == "A" and Or:IsForMe(d))
end

function UI.OrderTooltip(owner, d)
  local m = T.c.muted
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine(d.name .. (d.qty > 1 and (" x" .. d.qty) or ""), T.c.silver[1], T.c.silver[2], T.c.silver[3])
  GameTooltip:AddLine("From " .. RL.Guild.Short(d.from) .. "  ·  for " .. (d.to ~= "" and RL.Guild.Short(d.to) or "anyone who can craft it"),
    m[1], m[2], m[3])
  GameTooltip:AddLine(d.mats and "The requester brings the reagents." or "The requester has not got the reagents.", m[1], m[2], m[3])
  GameTooltip:AddLine(RL.Orders.STATUS[d.status] .. "  ·  " .. timeAgo(d.upd), m[1], m[2], m[3])
  local mats = RL.Recipes:ReagentStatus(d.recipe)
  if mats then
    GameTooltip:AddLine(" ")
    for _, mat in ipairs(mats) do
      GameTooltip:AddDoubleLine((mat.icon and ("|T" .. mat.icon .. ":14:14|t ") or "") .. (mat.name or ("item " .. mat.itemID)),
        tostring(mat.need * d.qty), 0.9, 0.9, 0.9, m[1], m[2], m[3])
    end
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("The craft and the trade happen in the game, by hand.", m[1], m[2], m[3], true)
  GameTooltip:Show()
end

local function guildRow(p, i)
  local row = CreateFrame("Button", nil, p)
  row:SetHeight(20)
  row:SetPoint("TOPLEFT", 0, -68 - (p.listTop or 0) - (i - 1) * 20)
  row:SetPoint("RIGHT", p, "RIGHT", 0, 0)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetTexture(T.WHITE)
  row.bg:SetVertexColor(1, 1, 1, i % 2 == 0 and 0.03 or 0)
  row.hl = row:CreateTexture(nil, "HIGHLIGHT")
  row.hl:SetAllPoints()
  row.hl:SetTexture(T.WHITE)
  T.Tint(row.hl, "crimson", 0.18)
  local function col(key, w, color)
    local fs = T.Text(row, 12, color or "silver")
    fs:SetPoint("LEFT", GCOL[key], 0)
    fs:SetWidth(w)
    fs:SetWordWrap(false)
    row[key] = fs
  end
  col("name", 154)
  col("level", 36, "muted")
  col("zone", 160, "muted")
  col("rank", 104, "muted")
  col("ledger", 126)
  -- Row actions (Orders, Assign): small buttons in the last columns.
  for k = 1, 3 do
    local b = T.Button(row, "", 58, 18, function(self)
      local a = self.action
      if a then a.fn(); UI:Refresh() end
    end)
    b:SetPoint("LEFT", GCOL.ledger + (k - 1) * 62, 0)
    b:Hide()
    row["act" .. k] = b
  end
  function row:PlaceActs(x)
    for k = 1, 3 do
      local b = self["act" .. k]
      b:ClearAllPoints()
      b:SetPoint("LEFT", x + (k - 1) * 62, 0)
    end
  end
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnClick", function(self, button)
    if self.data and self.data.session then
      if button == "RightButton" then
        RL.Raids:CycleKind(self.data.session)
        UI:Refresh()
        local fn = self:GetScript("OnEnter")
        if fn then fn(self) end
      end
      return
    end
    if button == "RightButton" then return end
    if p.view == "members" and self.data and self.data.name then return UI.ShowProfile(self.data.name) end
    if self.data and self.data.profile then return UI.ShowProfile(self.data.profile) end
    if self.data and self.data.header then RL.Guild:ToggleProfession(self.data) end
    if self.data and self.data.skillID and not self.data.header then UI.ViewMember(self.data) end
    if self.data and self.data.crafters then
      RL.Tracker:Toggle(self.data.id)
      UI:Refresh()
      local fn = self:GetScript("OnEnter")
      if fn then fn(self) end
    end
  end)
  row:SetScript("OnEnter", function(self)
    local d = self.data
    if d and d.tip then return d.tip(self) end
    if d and d.skillID and not d.header then return UI.MemberTooltip(self, d) end
    if d and d.role then return UI.OrderTooltip(self, d) end
    if not (d and d.crafters) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(d.name, T.c.silver[1], T.c.silver[2], T.c.silver[3])
    GameTooltip:AddLine(RL.Recipes:LineName(d.line), T.c.muted[1], T.c.muted[2], T.c.muted[3])
    for _, c in ipairs(d.crafters) do
      local col = c.online and T.c.ok or T.c.muted
      GameTooltip:AddLine(c.name .. (c.online and "" or "  (offline)"), col[1], col[2], col[3])
    end
    GameTooltip:AddLine(" ")
    local mats, ready = RL.Recipes:ReagentStatus(d.id)
    if not mats then
      GameTooltip:AddLine("Reagents: the game did not give them for this recipe.", T.c.muted[1], T.c.muted[2], T.c.muted[3], true)
    else
      GameTooltip:AddDoubleLine("Reagents", "in bags / need", T.c.silver[1], T.c.silver[2], T.c.silver[3],
        T.c.muted[1], T.c.muted[2], T.c.muted[3])
      for _, m in ipairs(mats) do
        local icon = m.icon and ("|T" .. m.icon .. ":14:14|t ") or ""
        local col = m.bags >= m.need and T.c.ok or (m.total >= m.need and T.c.warn or T.c.bad)
        local have = m.bags .. " / " .. m.need
        if m.total > m.bags then have = have .. string.format("  (+%d bank)", m.total - m.bags) end
        if m.price then have = T.Color("~" .. RL.Compat.Money(m.price * m.need) .. "  ", "muted") .. have end
        GameTooltip:AddDoubleLine(icon .. (m.name or ("item " .. m.itemID)), have, 0.9, 0.9, 0.9, col[1], col[2], col[3])
      end
      local total, missing, complete = RL.Recipes:Cost(mats)
      if total > 0 then
        local text = "~" .. RL.Compat.Money(total) .. (complete and "" or "+")
        if missing > 0 and missing < total then text = text .. "  (missing: ~" .. RL.Compat.Money(missing) .. ")" end
        GameTooltip:AddDoubleLine("Approx. cost", text, T.c.silver[1], T.c.silver[2], T.c.silver[3], T.c.warn[1], T.c.warn[2], T.c.warn[3])
        local oldest
        for _, m in ipairs(mats) do if m.age and (not oldest or m.age > oldest) then oldest = m.age end end
        GameTooltip:AddLine("Prices from your price addon" .. (oldest and oldest > 0 and (", up to " .. oldest .. " days old") or "") .. ".",
          T.c.muted[1], T.c.muted[2], T.c.muted[3])
      end
      if ready then
        GameTooltip:AddLine("You have everything for one craft.", T.c.ok[1], T.c.ok[2], T.c.ok[3])
      end
    end
    GameTooltip:AddLine(RL.Tracker:IsTracked(d.id) and "Click: stop tracking" or "Click: track (shopping list on screen)",
      T.c.info[1], T.c.info[2], T.c.info[3])
    GameTooltip:Show()
    UI.hoverRow = self
  end)
  row:SetScript("OnLeave", function() UI.hoverRow = nil; GameTooltip:Hide() end)
  return row
end

-- One list with view buttons, shared by the Guild tab (members) and the
-- Professions tab (recipes, guild crafters). top = room left above it.
local function buildList(p, views, top, nRows)
  p.view, p.offset, p.listTop, p.nRows = views[1][1], 0, top, nRows
  p.hasTitle = top == 0
  if p.hasTitle then
    p.title = T.Text(p, 16, "silver", T.TITLE_FONT)
    p.title:SetPoint("TOPLEFT", 4, -2)
    p.sub = T.Text(p, 11, "muted")
    p.sub:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -3)
  end

  -- Controls row: next to the title (panes with a title) or under the cards
  -- (Professions). The column headers sit below it, never under it.
  local ctrlY = p.hasTitle and -4 or (-28 - top)
  p.ctrlY = ctrlY
  p.viewBtns = {}
  if #views > 1 then
    local prev
    for k = #views, 1, -1 do
      local v = views[k]
      local b = T.Button(p, v[2], #views > 3 and 92 or 104, 20, function()
        p.view = v[1]
        p.offset = 0
        if p.view == "professions" then RL.Guild:QueryProfessions() end
        if p.view == "recipes" then p.search:SetFocus() end
        UI:Refresh()
      end)
      if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", 0, ctrlY) end
      b.view = v[1]
      p.viewBtns[#p.viewBtns + 1] = b
      prev = b
    end
  end
  p.offline = Check(p, "Show offline",
    function() return RL.charDB.guild.showOffline end,
    function(v) RL.charDB.guild.showOffline = v; p.offset = 0; UI:Refresh() end)
  if #views > 1 then
    p.offline:SetPoint("TOPLEFT", 2, ctrlY - 2) -- the view buttons hold the right side
  else
    p.offline:SetPoint("TOPRIGHT", -(p.offline.label:GetStringWidth() + 12), -28 - top) -- label is right of the box
    -- The guild list: guild mates on the world map (Modules/Map.lua).
    p.mapCheck = Check(p, "On world map",
      function() return RL.charDB.map.show end,
      function(v) RL.Map:SetShow(v) end)
    p.mapCheck:SetPoint("RIGHT", p.offline, "LEFT", -(p.mapCheck.label:GetStringWidth() + 20), 0)
    p.mapCheck:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Guild mates on the world map", 1, 1, 1)
      GameTooltip:AddLine("Members with Nemux Ledger show as dots in their class colour. "
        .. "Your position goes to the guild too (never from dungeons, raids or battlegrounds). "
        .. "/rq map share off stops sending it.", T.c.muted[1], T.c.muted[2], T.c.muted[3], true)
      GameTooltip:Show()
    end)
    p.mapCheck:HookScript("OnLeave", function() GameTooltip:Hide() end)
    p.hasMapCheck = true
  end

  -- Recipe search box (recipes view only)
  p.search = T.SearchBox(p, 196, "Type a recipe name...", function() p.offset = 0; UI:Refresh() end)
  p.search:SetHeight(20)
  p.search:SetPoint("TOPLEFT", 0, ctrlY)

  -- Recipe book controls (Professions tab): made after the search box they sit next to.
  if top > 0 then
    p.backBtn = T.Button(p, "« Back", 84, 20, function()
      p.view, p.book, p.offset = "professions", nil, 0
      p.search:SetText("")
      UI:Refresh()
    end)
    p.backBtn:SetPoint("TOPRIGHT", 0, ctrlY)
    p.bookTitle = T.Text(p, 12, "silver")
    p.bookTitle:SetPoint("LEFT", p.search, "RIGHT", 10, 0)
    p.bookTitle:SetPoint("RIGHT", p.backBtn, "LEFT", -8, 0)
    p.bookTitle:SetWordWrap(false)
  end

  p.head = {}
  for key, label in pairs({ name = "Name", level = "Lvl", zone = "Zone", rank = "Rank", ledger = "Nemux Ledger" }) do
    local fs = T.Text(p, 10, "muted")
    fs:SetPoint("TOPLEFT", GCOL[key], -52 - top)
    fs:SetText(label:upper())
    p.head[key] = fs
  end
  local rule = T.Rule(p, "bronze", 0.45)
  rule:SetPoint("TOPLEFT", 0, -65 - top)
  rule:SetPoint("TOPRIGHT", 0, -65 - top)
  p.headRule = rule

  p.rows = {}
  for i = 1, nRows do p.rows[i] = guildRow(p, i) end

  p.empty = T.Text(p, 12, "muted")
  p.empty:SetPoint("TOP", 0, -120 - top)
  p.empty:SetWidth(460)
  p.empty:SetJustifyH("CENTER")

  p.more = T.Text(p, 10, "muted")
  p.more:SetPoint("BOTTOMRIGHT", -4, 0)
  p.note = T.Text(p, 10, "muted")
  p.note:SetPoint("BOTTOMLEFT", 4, 0)
  p.note:SetPoint("RIGHT", p.more, "LEFT", -12, 0)
  p.note:SetJustifyH("LEFT")
  p.note:SetWordWrap(false)

  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, delta)
    p.offset = math.max(0, p.offset - delta * 3)
    UI:Refresh()
  end)
end

-- ---------------------------------------------------------------------------
-- Member profile (Guild tab): one member on one page, offline too.
-- ---------------------------------------------------------------------------
local PROFILE_TILES = { "Deaths", "This week", "Feats", "Honor kills", "Raids (30 d)" }

function UI.ShowProfile(name)
  UI:Show("guild")
  local p = panes.guild
  if not p then return end
  p.view, p.profileName = "profile", name
  UI:Refresh()
end

function UI.BuildProfile(p)
  local f = CreateFrame("Frame", nil, p)
  f:SetPoint("TOPLEFT", 0, -42)
  f:SetPoint("BOTTOMRIGHT", 0, 16)
  f:Hide()
  p.profileFrame, p.hasProfile = f, true
  p.profileBack = T.Button(p, "« Back", 84, 20, function()
    p.view, p.profileName = "members", nil
    UI:Refresh()
  end)
  p.profileBack:SetPoint("TOPRIGHT", 0, -4)
  p.profileBack:Hide()

  f.tiles = {}
  local tw = 116
  for i, label in ipairs(PROFILE_TILES) do
    local t = CreateFrame("Frame", nil, f, "BackdropTemplate")
    t:SetSize(tw, 44)
    t:SetPoint("TOPLEFT", (i - 1) * (tw + 6), 0)
    T.Panel(t, T.c.row, T.c.bronze)
    t.label = T.Text(t, 10, "muted")
    t.label:SetPoint("TOPLEFT", 8, -6)
    t.label:SetText(label:upper())
    t.value = T.Text(t, 17, "silver", T.TITLE_FONT)
    t.value:SetPoint("BOTTOMLEFT", 8, 5)
    f.tiles[i] = t
  end

  local profTitle = T.Section(f, "Professions", 296)
  profTitle:SetPoint("TOPLEFT", 2, -56)
  f.profs = {}
  for i = 1, 5 do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(296, 19)
    b:SetPoint("TOPLEFT", 0, -78 - (i - 1) * 19)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetTexture(T.WHITE)
    T.Tint(b.hl, "crimson", 0.18)
    b.left = T.Text(b, 12, "silver")
    b.left:SetPoint("LEFT", 4, 0)
    b.right = T.Text(b, 12, "info")
    b.right:SetPoint("RIGHT", -4, 0)
    b.right:SetJustifyH("RIGHT")
    b:SetScript("OnClick", function(self)
      if self.prof then
        UI:Show("profs")
        UI.ViewMember({ name = f.data.short, fullName = f.data.key, skillID = self.prof.line })
      end
    end)
    f.profs[i] = b
  end
  local cdTitle = T.Section(f, "Cooldowns", 296)
  cdTitle:SetPoint("TOPLEFT", 2, -182)
  f.cds = {}
  for i = 1, 4 do
    local l = T.Text(f, 12, "silver")
    l:SetPoint("TOPLEFT", 4, -206 - (i - 1) * 18)
    l:SetWidth(200)
    l:SetWordWrap(false)
    local r = T.Text(f, 12, "muted")
    r:SetPoint("TOPRIGHT", f, "TOPLEFT", 292, -206 - (i - 1) * 18)
    r:SetJustifyH("RIGHT")
    f.cds[i] = { l = l, r = r }
  end

  local X = 312
  local featTitle = T.Section(f, "Titles and feats", 296)
  featTitle:SetPoint("TOPLEFT", X, -56)
  f.feats = T.Text(f, 12, "silver")
  f.feats:SetPoint("TOPLEFT", X + 2, -80)
  f.feats:SetWidth(292)
  f.feats:SetJustifyV("TOP")
  local recentTitle = T.Section(f, "Recent", 296)
  recentTitle:SetPoint("TOPLEFT", X, -152)
  f.recent = {}
  for i = 1, 6 do
    local l = T.Text(f, 12, "silver")
    l:SetPoint("TOPLEFT", X + 2, -176 - (i - 1) * 18)
    l:SetWidth(240)
    l:SetWordWrap(false)
    local r = T.Text(f, 11, "muted")
    r:SetPoint("TOPRIGHT", f, "TOPLEFT", X + 296, -176 - (i - 1) * 18)
    r:SetJustifyH("RIGHT")
    f.recent[i] = { l = l, r = r }
  end
  f.noData = T.Text(f, 12, "muted")
  f.noData:SetPoint("TOPLEFT", X + 2, -80)
  f.noData:SetWidth(292)
end

function UI.RefreshProfile(p)
  local f = p.profileFrame
  local d = RL.Profiles:Get(p.profileName)
  f.data = d
  p.title:SetText(d.me and (d.short .. T.Color("  (you)", "ok")) or T.ClassColored(d.short, d.classFile))
  local bits = {}
  if d.level then bits[#bits + 1] = "Level " .. d.level .. " " .. (d.className or "") end
  if d.rank then bits[#bits + 1] = d.rank end
  bits[#bits + 1] = d.online and T.Color("online" .. (d.zone and d.zone ~= "" and (" in " .. d.zone) or ""), "ok") or "offline"
  bits[#bits + 1] = d.version and ("Nemux Ledger " .. d.version) or "no Nemux Ledger seen"
  p.sub:SetText(table.concat(bits, "  ·  "))
  p.note:SetText("Built from what Nemux Ledger has synced. Click a profession to open the recipe book.")

  local function n(v) return v ~= nil and tostring(v) or T.Color("?", "muted") end
  local vals = { n(d.deaths), n(d.week), #d.feats .. T.Color("/" .. d.featTotal, "muted"), n(d.hk),
    d.raidTotal > 0 and (d.raidNights .. T.Color("/" .. d.raidTotal, "muted")) or T.Color("-", "muted") }
  for i, t in ipairs(f.tiles) do t.value:SetText(vals[i]) end

  for i, b in ipairs(f.profs) do
    local pr = d.profs[i]
    b.prof = pr
    if pr then
      local rank = pr.rank and T.Color("  " .. pr.rank .. "/" .. (pr.max or "?"), "muted") or ""
      b.left:SetText(pr.name .. rank)
      b.right:SetText(pr.recipes > 0 and (pr.recipes .. " recipes »") or (d.me and "open »" or ""))
      b:Show()
    else
      b:Hide()
    end
  end
  if #d.profs == 0 then
    f.profs[1].left:SetText(T.Color("Nothing shared yet.", "muted")); f.profs[1].right:SetText(""); f.profs[1]:Show()
  end

  for i, c in ipairs(f.cds) do
    local cd = d.cds[i]
    if cd then
      c.l:SetText(cd.name)
      local left = RL.Cooldowns.Left(cd.readyAt)
      c.r:SetText(left and T.Color(left, "warn") or T.Color("Ready", "ok"))
    elseif i == 1 then
      c.l:SetText(T.Color("No profession cooldowns.", "muted")); c.r:SetText("")
    else
      c.l:SetText(""); c.r:SetText("")
    end
  end

  local lines = {}
  for _, t in ipairs(d.titles) do lines[#lines + 1] = T.Color(t, "warn") end
  local names = {}
  for k, id in ipairs(d.feats) do
    if k > 6 then names[#names + 1] = T.Color("+" .. (#d.feats - 6) .. " more", "muted"); break end
    names[#names + 1] = RL.Feats.byId[id].name
  end
  if #names > 0 then lines[#lines + 1] = T.Color("Latest feats: ", "muted") .. table.concat(names, ", ") end
  if d.orders > 0 then lines[#lines + 1] = T.Color(d.orders .. " open crafting request" .. (d.orders > 1 and "s" or ""), "info") end
  f.feats:SetText(table.concat(lines, "\n"))
  f.noData:SetShown(not d.hasData and #lines == 0)
  f.noData:SetText(d.short .. " has not shared anything yet. They need Nemux Ledger to show their deaths, feats and professions here.")

  for i, r in ipairs(f.recent) do
    local e = d.recent[i]
    if e then
      r.l:SetText(RL.Chronicle:Text(e)); r.r:SetText(timeAgo(e.ts))
    elseif i == 1 then
      r.l:SetText(T.Color("Nothing in the chronicle yet.", "muted")); r.r:SetText("")
    else
      r.l:SetText(""); r.r:SetText("")
    end
  end
end

local function buildGuild(p)
  buildList(p, { { "members", "Members" } }, 0, GUILD_ROWS)
  UI.BuildProfile(p)
end

local function sortedMembers()
  local G = RL.Guild
  local showOffline = RL.charDB.guild.showOffline
  local list = {}
  for _, m in ipairs(G.members) do
    if m.online or showOffline then list[#list + 1] = m end
  end
  table.sort(list, function(a, b)
    if a.online ~= b.online then return a.online end
    local pa, pb = G.peers[a.name] and 1 or 0, G.peers[b.name] and 1 or 0
    if pa ~= pb then return pa > pb end
    local ra, rb = a.rankIndex or 99, b.rankIndex or 99
    if ra ~= rb then return ra < rb end
    return (a.short or "") < (b.short or "")
  end)
  return list
end

local function setHeaders(p, labels)
  for key, fs in pairs(p.head) do fs:SetText(labels[key] or "") end
end

-- Skill for a member row in the professions view. The game reports 1 in
-- Forever, so the real value comes from the member's own addon.
local function memberSkill(d)
  local G = RL.Guild
  if G:IsMe(d.name) then
    for _, prof in ipairs(RL.Compat.MyProfessions()) do
      if prof.skillLine == d.skillID then return T.Color(prof.rank, "silver") end
    end
  end
  local pr = G:SavedProfession(d.fullName or d.name, d.skillID)
  if pr then return T.Color(pr.rank, "silver") end
  if (tonumber(d.skill) or 0) > 1 then return tostring(d.skill) end
  return T.Color("?", "muted")
end

local function refreshGuild(p)
  local G = RL.Guild
  for _, row in ipairs(p.rows) do row:Hide(); row.data = nil end
  p.more:SetText("")
  p.note:SetText("")

  local isBook = p.view == "book" and p.book ~= nil
  local isRecipes = p.view == "recipes" or isBook
  local isCD = p.view == "cooldowns"
  local isOrders = p.view == "orders"
  p.search:SetShown(isRecipes and IsInGuild())
  if p.hasMapCheck == true then -- (frames answer any field name in the test mock)
    p.mapCheck:SetShown(p.view == "members" and IsInGuild())
    p.mapCheck:Refresh()
  end
  for i, row in ipairs(p.rows) do
    row.act1:Hide(); row.act2:Hide(); row.act3:Hide()
    row.bg:SetVertexColor(1, 1, 1, i % 2 == 0 and 0.03 or 0)
    row.name:SetWidth((isRecipes or isCD or isOrders) and 196 or 154)
    row.rank:SetWidth(isRecipes and 236 or 104)
  end
  for _, b in ipairs(p.viewBtns) do
    b:SetShown(IsInGuild() and not isBook)
    b:SetActive(b.view == p.view)
    if b.view == "orders" then
      local n = RL.Orders:Waiting()
      b:SetLabel(n > 0 and ("Orders " .. T.Color("(" .. n .. ")", "warn")) or "Orders")
    end
  end
  if not p.hasTitle then
    p.bookFrame:SetShown(isBook)
    p.backBtn:SetShown(isBook)
    p.bookTitle:SetShown(isBook)
  end

  if not IsInGuild() then
    if p.hasTitle then p.title:SetText("No guild"); p.sub:SetText("") end
    p.offline:Hide()
    setHeaders(p, {})
    p.empty:SetText(p.hasTitle and "You are not in a guild. Everything else in the addon works solo."
      or "Recipe search and guild crafters need a guild. Your own professions above still work.")
    p.empty:Show()
    return
  end
  if p.hasTitle then
    p.title:SetText(G.info and G.info.name or "Guild")
    local peers = G:PeerCount()
    p.sub:SetText(string.format("%d online of %d  ·  %s", G.online, G.total,
      peers > 0 and (T.Color(peers + 1, "ok") .. " with Nemux Ledger (you included)") or "only you have Nemux Ledger online"))
  end
  if p.hasProfile == true then -- (frames answer any field name in the test mock)
    local on = p.view == "profile" and p.profileName ~= nil
    p.profileFrame:SetShown(on)
    p.profileBack:SetShown(on)
    for _, fs in pairs(p.head) do fs:SetShown(not on) end
    p.headRule:SetShown(not on)
    if on then
      p.offline:Hide()
      p.empty:Hide()
      UI.RefreshProfile(p)
      return
    end
  end

  local list
  if p.view == "members" then
    p.offline:Show()
    setHeaders(p, { name = "NAME", level = "LVL", zone = "ZONE", rank = "RANK", ledger = "LEDGER  ·  DEATHS" })
    list = sortedMembers()
    p.empty:SetText(G.total == 0 and "Loading the guild list..." or "Nobody online right now. Tick 'Show offline' to see everyone.")
    p.note:SetText("Click a member to see their profile.")
  elseif isBook then
    p.offline:Hide()
    local b = p.book
    local who = G.Short(b.name)
    local n, at = RL.Recipes:MemberCount(b.fullName or b.name, b.skillID)
    setHeaders(p, {})
    local member = G.byName[G.FullName(b.fullName or b.name) or ""]
    p.bookTitle:SetText(string.format("%s  ·  %s  ·  %d recipes%s",
      T.ClassColored(who, member and member.classFile or b.classFile), RL.Recipes:LineName(b.skillID), n,
      at and T.Color("  ·  synced " .. timeAgo(at), "muted") or ""))
    p.note:SetText("Click a recipe for details  ·  Shift-click: link it in chat  ·  synced by Nemux Ledger, works offline")
    p.empty:Hide()
    UI.RefreshBook(p, n)
    return
  elseif isOrders then
    p.offline:Hide()
    setHeaders(p, { name = "REQUEST", zone = "FROM  >  TO", rank = "STATUS" })
    list = orderList()
    p.note:SetText("|T" .. BAG_ICON .. ":12:12|t brings reagents  ·  highlighted: waiting for you  ·  ask for a craft from a crafter's recipe book")
    p.empty:SetText("No crafting requests yet.\nOpen a guild crafter's recipe book, pick a recipe and press Request.")
  elseif isCD then
    p.offline:Hide()
    setHeaders(p, { name = "COOLDOWN", zone = "WHO", rank = "READY" })
    list = RL.Cooldowns:Rows()
    p.note:SetText("Your characters and guild mates with Nemux Ledger. Open a profession window once to add new cooldowns.")
    p.empty:SetText("No profession cooldowns known yet.\nMooncloth, transmutes and the Salt Shaker show up here once someone has them.")
  elseif isRecipes then
    p.offline:Hide()
    setHeaders(p, { zone = "PROFESSION", rank = "WHO CAN CRAFT" })
    local mine, people, total = RL.Recipes:Stats()
    p.note:SetText(string.format("Your recipes: %d  ·  from %d guild mates: %d. Open your profession window once to share yours.",
      mine, people, total))
    list = RL.Recipes:Search(p.search:GetText()) or {}
    local q = p.search:GetText() or ""
    if #q < 2 then
      p.empty:SetText("Type at least 2 letters of a recipe name, for example 'bracer' or 'elixir'.\nOnly members with Nemux Ledger are searched.")
    else
      p.empty:SetText("Nobody with Nemux Ledger knows a recipe like that yet.")
    end
  else
    p.offline:Show()
    G:QueryProfessions()
    setHeaders(p, { name = "PROFESSION / MEMBER", level = "SKILL", zone = "ZONE", ledger = "MEMBERS" })
    list = G:Professions(RL.charDB.guild.showOffline)
    p.note:SetText("Click a member to see their recipes (synced, works offline). Shift-click: the game's window.")
    p.empty:SetText("No guild crafters known yet. Members show up here when they are online,\nor once their Nemux Ledger has shared their professions.")
  end
  p.empty:SetShown(#list == 0)

  local maxOffset = math.max(0, #list - p.nRows)
  if p.offset > maxOffset then p.offset = maxOffset end

  for i, row in ipairs(p.rows) do
    local d = list[i + p.offset]
    if d then
      row.data = d
      if p.view == "members" then
        row.name:SetText(d.online and T.ClassColored(d.short, d.classFile) or T.Color(d.short, "muted"))
        row.level:SetText(d.level or "")
        row.zone:SetText(d.online and (d.zone or "") or "offline")
        row.rank:SetText(d.rank or "")
        local peer = G:PeerFor(d.name)
        if G:IsMe(d.name) then
          local s = RL.Deaths:Stats()
          row.ledger:SetText(T.Color("you", "ok") .. T.Color(string.format("  ·  %d", s and s.total or 0), "muted"))
        elseif peer then
          row.ledger:SetText(T.Color("v" .. peer.version, "ok") .. T.Color(string.format("  ·  %d", peer.deaths or 0), "muted"))
        else
          row.ledger:SetText(T.Color("-", "muted"))
        end
        row:SetAlpha(d.online and 1 or 0.6)
      elseif isOrders and d.section then
        row.name:SetText(T.Color(ORDER_SECTION[d.section] .. "  (" .. d.count .. ")", d.section == "craft" and "warn" or "muted"))
        row.level:SetText(""); row.zone:SetText(""); row.rank:SetText(""); row.ledger:SetText("")
        row:SetAlpha(1)
      elseif isOrders then
        local meta = RL.Recipes:Meta(d.recipe)
        local icon = meta.icon and ("|T" .. meta.icon .. ":16:16|t ") or ""
        local nameText = meta.hex and ("|c" .. meta.hex .. d.name .. "|r") or d.name
        row.name:SetText(icon .. nameText .. (d.qty > 1 and T.Color(" x" .. d.qty, "warn") or "")
          .. (d.mats and ("  |T" .. BAG_ICON .. ":13:13|t") or ""))
        row.level:SetText("")
        if orderWaitsOnMe(d) then
          local c = T.c.warn
          row.bg:SetVertexColor(c[1], c[2], c[3], 0.10)
        end
        local function nm(n)
          if n == "" then return T.Color("anyone", "muted") end
          if RL.Guild:IsMe(n) then return T.Color("you", "ok") end
          local m = RL.Guild.byName[RL.Guild.FullName(n) or ""]
          local short = RL.Guild.Short(n)
          return T.ClassColored(short:match("^(%S+)") or short, m and m.classFile) -- first name: the tooltip has the full one
        end
        row.zone:SetText(nm(d.from) .. T.Color("  >  ", "muted") .. nm(d.to))
        row.rank:SetText(T.Color("• " .. RL.Orders.STATUS[d.status], ORDER_COLOR[d.status])
          .. T.Color("  " .. shortAgo(d.upd), "muted"))
        row.ledger:SetText("")
        for k, a in ipairs(UI.OrderActions(d)) do
          local b = row["act" .. k]
          if b then b.action = { fn = a[2] }; b:SetLabel(a[1]); b:Show() end
        end
        row:SetAlpha((d.status == "D" or d.status == "X" or d.status == "N") and 0.6 or 1)
      elseif isCD then
        row.name:SetText(d.name)
        row.level:SetText("")
        local who = d.me and T.Color("you", "ok") or (d.online and T.ClassColored(d.who, d.classFile) or T.Color(d.who, "muted"))
        row.zone:SetText(who .. (d.mine and not d.me and T.Color("  (your alt)", "muted") or ""))
        local left = RL.Cooldowns.Left(d.readyAt)
        row.rank:SetText(left and T.Color(left, "warn") or T.Color("Ready", "ok"))
        row.ledger:SetText("")
        row:SetAlpha(1)
      elseif isRecipes then
        row.name:SetText(RL.Tracker:IsTracked(d.id) and (T.Color("» ", "info") .. T.Color(d.name, "info")) or d.name)
        row.level:SetText("")
        row.zone:SetText(RL.Recipes:LineName(d.line))
        local names = {}
        for k, c in ipairs(d.crafters) do
          if k > 4 then names[#names + 1] = T.Color("+" .. (#d.crafters - 4), "muted"); break end
          names[#names + 1] = c.me and T.Color("you", "ok") or (c.online and T.ClassColored(c.name, c.classFile) or T.Color(c.name, "muted"))
        end
        row.rank:SetText(table.concat(names, ", "))
        row.ledger:SetText("")
        row:SetAlpha(1)
      elseif d.header then
        local icon = d.icon and ("|T" .. d.icon .. ":14:14|t ") or ""
        row.name:SetText(icon .. (d.collapsed and "+ " or "- ") .. d.name .. (d.secondary and T.Color("  secondary", "muted") or ""))
        row.level:SetText("")
        row.zone:SetText("")
        row.rank:SetText("")
        row.ledger:SetText(string.format("%d %s", d.online, T.Color("online of " .. d.players, "muted")))
        row:SetAlpha(1)
      else
        row.name:SetText("     " .. (d.online and T.ClassColored(G.Short(d.name), d.classFile) or T.Color(G.Short(d.name), "muted")))
        row.level:SetText(memberSkill(d))
        row.zone:SetText(d.online and (d.zone or "") or "offline")
        row.rank:SetText("")
        local n = RL.Recipes:MemberCount(d.fullName or d.name, d.skillID)
        if RL.Guild:IsMe(d.fullName or d.name) then
          row.ledger:SetText(T.Color("open »", "info"))
        elseif n > 0 then
          row.ledger:SetText(T.Color(n .. " recipes »", "info"))
        else
          row.ledger:SetText(T.Color("not synced", "muted"))
        end
        row:SetAlpha(d.online and 1 or 0.6)
      end
      row:Show()
    end
  end
  if #list > p.nRows then
    p.more:SetText(string.format("%d-%d of %d  ·  scroll for more", p.offset + 1, math.min(#list, p.offset + p.nRows), #list))
  end
end

-- ---------------------------------------------------------------------------
-- Recipe book: one member's recipes laid out like the game's profession
-- window. Categories on the left (collapsible), the chosen recipe on the right.
-- Built from synced data, so it works while the member is offline.
-- ---------------------------------------------------------------------------
local BOOK_ROWS, BOOK_ROW_H, BOOK_LIST_W, BOOK_MATS = 14, 18, 292, 7
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function recipeTooltip(owner, r)
  if not r then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  local ok
  if r.meta.itemID then
    ok = pcall(GameTooltip.SetItemByID, GameTooltip, r.meta.itemID)
  else
    ok = pcall(GameTooltip.SetSpellByID, GameTooltip, r.id)
  end
  if not ok then GameTooltip:AddLine(r.meta.name, 1, 1, 1) end
  GameTooltip:Show()
end

local function linkRecipe(r)
  if not (r and ChatEdit_InsertLink) then return end
  local link
  if r.meta.itemID and C_Item and C_Item.GetItemInfo then
    local ok, _, l = pcall(C_Item.GetItemInfo, r.meta.itemID)
    if ok then link = l end
  end
  if not link and C_Spell and C_Spell.GetSpellLink then
    local ok, l = pcall(C_Spell.GetSpellLink, r.id)
    if ok then link = l end
  end
  if type(link) == "string" then ChatEdit_InsertLink(link) end
end

local function bookRow(p, f, i)
  local row = CreateFrame("Button", nil, f)
  row:SetSize(BOOK_LIST_W, BOOK_ROW_H)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * BOOK_ROW_H)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetTexture(T.WHITE)
  row.hl = row:CreateTexture(nil, "HIGHLIGHT")
  row.hl:SetAllPoints()
  row.hl:SetTexture(T.WHITE)
  T.Tint(row.hl, "crimson", 0.15)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(14, 14)
  row.icon:SetPoint("LEFT", 16, 0)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  row.text = T.Text(row, 12, "silver")
  row.text:SetWordWrap(false)
  row.mark = T.Text(row, 10, "muted")
  row.mark:SetPoint("RIGHT", -6, 0)
  row.mark:SetJustifyH("RIGHT")
  row:SetScript("OnClick", function(self)
    local d = self.data
    if not d then return end
    if d.header then
      p.bookCollapsed[d.name] = not p.bookCollapsed[d.name]
    elseif IsShiftKeyDown and IsShiftKeyDown() then
      linkRecipe(d)
      return
    else
      p.bookSel = d.id
    end
    UI:Refresh()
  end)
  row:SetScript("OnEnter", function(self)
    if self.data and not self.data.header then recipeTooltip(self, self.data) end
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return row
end

function UI.BuildBook(p, top)
  p.bookCollapsed, p.bookOffset = {}, 0
  local f = CreateFrame("Frame", nil, p)
  f:SetPoint("TOPLEFT", 0, -70 - top)
  f:SetPoint("BOTTOMRIGHT", 0, 16)
  f:Hide()
  p.bookFrame = f

  -- Left: the list
  f.rows = {}
  for i = 1, BOOK_ROWS do f.rows[i] = bookRow(p, f, i) end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    p.bookOffset = math.max(0, (p.bookOffset or 0) - delta * 3)
    UI:Refresh()
  end)
  f.more = T.Text(f, 10, "muted")
  f.more:SetPoint("TOPLEFT", 4, -BOOK_ROWS * BOOK_ROW_H - 2)
  f.empty = T.Text(f, 12, "muted")
  f.empty:SetPoint("TOP", 0, -40)
  f.empty:SetWidth(520)
  f.empty:SetJustifyH("CENTER")

  -- Right: the chosen recipe
  local d = CreateFrame("Frame", nil, f, "BackdropTemplate")
  d:SetPoint("TOPLEFT", BOOK_LIST_W + 8, 0)
  d:SetPoint("BOTTOMRIGHT", 0, 0)
  T.Panel(d, T.c.row, T.c.bronze)
  f.detail = d
  d.icon = T.Icon(d, 40)
  d.icon:SetPoint("TOPLEFT", 10, -10)
  d.icon:EnableMouse(true)
  d.icon:SetScript("OnEnter", function(self) recipeTooltip(self, d.data) end)
  d.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
  d.name = T.Text(d, 13, "silver")
  d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 9, -2)
  d.name:SetPoint("RIGHT", -10, 0)
  d.name:SetWordWrap(false)
  d.cat = T.Text(d, 11, "muted")
  d.cat:SetPoint("BOTTOMLEFT", d.icon, "BOTTOMRIGHT", 9, 2)
  d.cat:SetPoint("RIGHT", -10, 0)
  d.cat:SetWordWrap(false)

  local matsTitle = T.Section(d, "Reagents", 90)
  matsTitle:SetPoint("TOPLEFT", 10, -60)
  d.track = Button(d, "Track", 96, function()
    if d.data then RL.Tracker:Toggle(d.data.id); UI:Refresh() end
  end)
  d.track:SetPoint("TOPRIGHT", -10, -56)
  d.request = Button(d, "Request", 96, function()
    if not (d.data and p.book) then return end
    local o, why = RL.Orders:Request(d.data.id, p.book.fullName or p.book.name)
    if o then
      RL:Print("Request sent to %s: %s%s. They see it when they are online.", RL.Guild.Short(p.book.name),
        RL.Recipes:RecipeName(d.data.id), o.qty > 1 and (" x" .. o.qty) or "")
    else
      RL:Print(({ toomany = "You already have 10 open requests. Cancel one in Professions > Orders.",
        max = "That request is already at 20.", self = "That is your own recipe." })[why] or "Could not make the request.")
    end
    UI:Refresh()
  end)
  d.request:SetPoint("RIGHT", d.track, "LEFT", -4, 0)
  d.matsHead = T.Text(d, 10, "muted")
  d.matsHead:SetPoint("TOPRIGHT", -10, -84)
  d.matsHead:SetJustifyH("RIGHT")
  d.matsHead:SetText("bags / need")
  d.mats = {}
  for i = 1, BOOK_MATS do
    local y = -98 - (i - 1) * 17
    local icon = d:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("TOPLEFT", 12, y)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local name = T.Text(d, 12, "silver")
    name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    name:SetWidth(176)
    name:SetWordWrap(false)
    local count = T.Text(d, 12, "silver")
    count:SetPoint("TOPRIGHT", -10, y - 1)
    count:SetJustifyH("RIGHT")
    d.mats[i] = { icon = icon, name = name, count = count }
  end
  d.cost = T.Text(d, 11, "warn")
  d.known = T.Text(d, 11, "muted")
  d.known:SetPoint("BOTTOMLEFT", 10, 10)
  d.known:SetPoint("BOTTOMRIGHT", -10, 10)
  d.known:SetJustifyH("LEFT")
  d.known:SetWordWrap(false)
end

local function categoryOrder(a, b)
  if a == "Other" then return false end
  if b == "Other" then return true end
  return a < b
end

local function refreshDetail(p, r)
  local d = p.bookFrame.detail
  d.data = r
  local m = r.meta
  d.icon.tex:SetTexture(m.icon or QUESTION)
  d.name:SetText(m.hex and ("|c" .. m.hex .. m.name .. "|r") or m.name)
  d.cat:SetText(m.category .. "  ·  " .. RL.Recipes:LineName(r.line))
  d.track:SetLabel(RL.Tracker:IsTracked(r.id) and "Untrack" or "Track")
  local mine = p.book and RL.Orders:Existing(r.id, RL.Guild.FullName(p.book.fullName or p.book.name) or p.book.name)
  d.request:SetLabel(mine and ("Request +1 (" .. mine.qty .. ")") or "Request")

  local mats, ready = RL.Recipes:ReagentStatus(r.id)
  d.icon:SetStatus(mats and ready and "ok" or "bronze")
  local last = nil
  for i, line in ipairs(d.mats) do
    local mat = mats and mats[i]
    if not mats and i == 1 then
      line.icon:SetTexture(nil)
      line.name:SetText(T.Color("The game has not given the reagents yet.", "muted"))
      line.count:SetText("")
      last = line
    elseif mat and i == BOOK_MATS and #mats > BOOK_MATS then
      line.icon:SetTexture(nil)
      line.name:SetText(T.Color("+" .. (#mats - BOOK_MATS + 1) .. " more", "muted"))
      line.count:SetText("")
      last = line
    elseif mat then
      line.icon:SetTexture(mat.icon or QUESTION)
      line.name:SetText(mat.name or ("item " .. mat.itemID))
      local key = mat.bags >= mat.need and "ok" or (mat.total >= mat.need and "warn" or "bad")
      local text = mat.bags .. " / " .. mat.need
      if mat.total > mat.bags then text = T.Color("+" .. (mat.total - mat.bags) .. " bank  ", "muted") .. text end
      line.count:SetText(T.Color(text, key))
      last = line
    else
      line.icon:SetTexture(nil)
      line.name:SetText("")
      line.count:SetText("")
    end
  end

  d.cost:ClearAllPoints()
  d.cost:SetPoint("TOPLEFT", last and last.icon or d.matsHead, "BOTTOMLEFT", 0, -8)
  local total, missing, complete = 0, 0, true
  if mats then total, missing, complete = RL.Recipes:Cost(mats) end
  if total > 0 then
    local text = "Approx. cost ~" .. RL.Compat.Money(total) .. (complete and "" or "+")
    if missing > 0 and missing < total then text = text .. T.Color("   missing ~" .. RL.Compat.Money(missing), "muted") end
    d.cost:SetText(text)
  else
    d.cost:SetText(mats and ready and T.Color("You have everything for one craft.", "ok") or "")
  end
  if total > 0 and mats and ready then d.cost:SetText(d.cost:GetText() .. T.Color("   · ready", "ok")) end

  local names = {}
  for k, c in ipairs(r.others) do
    if k > 4 then names[#names + 1] = "+" .. (#r.others - 4); break end
    names[#names + 1] = c.me and T.Color("you", "ok") or (c.online and T.ClassColored(c.name, c.classFile) or c.name)
  end
  d.known:SetText(#names > 0 and ("Also known by: " .. table.concat(names, ", "))
    or ("Only " .. RL.Guild.Short(p.book.name) .. " knows this one in the guild."))
end

function UI.RefreshBook(p, n)
  local f, b = p.bookFrame, p.book
  local query = p.search:GetText() or ""
  local recipes = RL.Recipes:MemberRecipes(b.fullName or b.name, b.skillID, query)

  -- Group by category, like the game's window.
  local groups, order = {}, {}
  for _, r in ipairs(recipes) do
    r.meta = RL.Recipes:Meta(r.id)
    local c = r.meta.category
    if not groups[c] then groups[c] = {}; order[#order + 1] = c end
    local g = groups[c]
    g[#g + 1] = r
  end
  table.sort(order, categoryOrder)
  local flat, selected, first = {}, nil, nil
  for _, c in ipairs(order) do
    local collapsed = p.bookCollapsed[c] and query == ""
    flat[#flat + 1] = { header = true, name = c, count = #groups[c], collapsed = collapsed }
    for _, r in ipairs(groups[c]) do
      first = first or r
      if r.id == p.bookSel then selected = r end
      if not collapsed then flat[#flat + 1] = r end
    end
  end
  selected = selected or first
  p.bookSel = selected and selected.id

  local maxOffset = math.max(0, #flat - BOOK_ROWS)
  p.bookOffset = math.min(p.bookOffset or 0, maxOffset)
  for i, row in ipairs(f.rows) do
    local d = flat[i + p.bookOffset]
    row.data = d
    if not d then
      row:Hide()
    elseif d.header then
      row.bg:SetVertexColor(T.c.crimson[1], T.c.crimson[2], T.c.crimson[3], 0.22)
      row.icon:Hide()
      row.text:ClearAllPoints()
      row.text:SetPoint("LEFT", 6, 0)
      row.text:SetPoint("RIGHT", row.mark, "LEFT", -4, 0)
      row.text:SetText((d.collapsed and "+  " or "-  ") .. d.name)
      T.SetColor(row.text, "silver")
      row.mark:SetText(T.Color(d.count, "muted"))
      row:Show()
    else
      local sel = selected and d.id == selected.id
      row.bg:SetVertexColor(T.c.crimson[1], T.c.crimson[2], T.c.crimson[3], sel and 0.35 or 0)
      row.icon:SetTexture(d.meta.icon or QUESTION)
      row.icon:Show()
      row.text:ClearAllPoints()
      row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
      row.text:SetPoint("RIGHT", row.mark, "LEFT", -4, 0)
      row.text:SetText(d.meta.hex and ("|c" .. d.meta.hex .. d.meta.name .. "|r") or d.meta.name)
      local mats, ready = RL.Recipes:ReagentStatus(d.id)
      local tracked = RL.Tracker:IsTracked(d.id)
      row.mark:SetText((tracked and T.Color("» ", "info") or "") .. (mats and ready and T.Color("●", "ok") or ""))
      row:Show()
    end
  end
  f.more:SetText("") -- the counter lives in the footer, like the other lists
  p.more:SetText(#flat > BOOK_ROWS and string.format("%d-%d of %d  ·  scroll",
    p.bookOffset + 1, math.min(#flat, p.bookOffset + BOOK_ROWS), #flat) or "")

  local who = RL.Guild.Short(b.name)
  if n == 0 then
    f.empty:SetText(who .. " has not shared " .. RL.Recipes:LineName(b.skillID) .. " yet.\nThey need Nemux Ledger and to open that profession window once."
      .. (RL.ProfLinks:HowToOpen(b) and "\nShift-click them in Guild crafters to try the game's window." or ""))
  else
    f.empty:SetText("No recipe of " .. who .. " matches that.")
  end
  f.empty:SetShown(selected == nil)
  f.detail:SetShown(selected ~= nil)
  if selected then refreshDetail(p, selected) end
end

-- ---------------------------------------------------------------------------
-- Professions pane: my professions as cards (click opens the window), then
-- recipe search and guild crafters below.
-- ---------------------------------------------------------------------------
local PROF_TOP = 44
local OPEN_FAIL = {
  combat = "Professions can't be opened in combat.",
  nowindow = "This profession has no window to open.",
  failed = "The game did not open that profession. Try the spellbook.",
}

local function openProfession(e)
  local ok, why = RL.Compat.OpenProfession(e and e.skillLine)
  if not ok then RL:Print(OPEN_FAIL[why] or OPEN_FAIL.failed) end
end
UI.OpenProfession = openProfession

local function profTooltip(self)
  local e = self.entry
  if not e then return end
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(e.name, T.c.silver[1], T.c.silver[2], T.c.silver[3])
  GameTooltip:AddLine(string.format("Skill %d / %d", e.rank, e.max), T.c.muted[1], T.c.muted[2], T.c.muted[3])
  if RL.Compat.CanOpenProfession(e.skillLine) then
    local open = RL.Compat.OpenProfessionLine() == e.skillLine
    GameTooltip:AddLine(open and "Click: close the window" or "Click: open the profession window", T.c.info[1], T.c.info[2], T.c.info[3])
  else
    GameTooltip:AddLine("Gathering: no window to open.", T.c.muted[1], T.c.muted[2], T.c.muted[3])
  end
  GameTooltip:Show()
end
UI.ProfTooltip = profTooltip

local function profCard(p, w, main)
  local c = CreateFrame("Button", nil, p, "BackdropTemplate")
  c:SetSize(w, 40)
  c.main = main
  T.Panel(c, T.c.row, T.c.bronze)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(main and 28 or 24, main and 28 or 24)
  c.icon:SetPoint("LEFT", 6, 0)
  c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  c.name = T.Text(c, main and 12 or 11, "silver")
  c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 7, 0)
  c.name:SetPoint("RIGHT", -6, 0)
  c.name:SetWordWrap(false)
  if main then
    c.bar = CreateFrame("StatusBar", nil, c, "BackdropTemplate")
    T.Panel(c.bar, T.FIELD, { 0, 0, 0, 1 })
    c.bar:SetStatusBarTexture(T.WHITE)
    c.bar:SetStatusBarColor(T.c.bronze[1], T.c.bronze[2], T.c.bronze[3], 0.9)
    T.OnTheme(function() c.bar:SetStatusBarColor(T.c.bronze[1], T.c.bronze[2], T.c.bronze[3], 0.9) end)
    c.bar:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 7, 0)
    c.bar:SetPoint("RIGHT", -6, 0)
    c.bar:SetHeight(11)
    c.value = T.Text(c.bar, 10, "silver")
    c.value:SetPoint("CENTER", 0, 0)
    c.value:SetJustifyH("CENTER")
  else
    c.value = T.Text(c, 11, "muted")
    c.value:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 7, 0)
  end
  c:SetScript("OnClick", function(self) openProfession(self.entry); C_Timer.After(0.3, function() UI:RefreshIfVisible("profs") end) end)
  c:SetScript("OnEnter", function(self)
    if self.clickable then self:SetBackdropBorderColor(unpack(T.c.silver)) end
    profTooltip(self)
  end)
  c:SetScript("OnLeave", function(self) self:Paint(); GameTooltip:Hide() end)
  function c:Paint()
    local open = self.entry and RL.Compat.OpenProfessionLine() == self.entry.skillLine
    self:SetBackdropBorderColor(unpack(open and T.c.crimson or T.c.bronze))
  end
  return c
end

local function buildProfs(p)
  local title = T.Section(p, "My professions", 120)
  title:SetPoint("TOPLEFT", 4, -2)
  title.rule:Hide()
  p.profHint = T.Text(p, 10, "muted")
  p.profHint:SetPoint("LEFT", title, "RIGHT", 10, -1)
  p.profHint:SetText("click to open")
  p.cards = {}
  local x = 0
  for i = 1, 5 do
    local main = i <= 2
    local w = main and 146 or 96
    local card = profCard(p, w, main)
    card:SetPoint("TOPLEFT", x, -22)
    p.cards[i] = card
    x = x + w + 7
  end
  p.noProfs = T.Text(p, 12, "muted")
  p.noProfs:SetPoint("TOPLEFT", 4, -34)
  p.noProfs:SetText("No professions learned yet. Visit a trainer in any capital.")
  buildList(p, { { "professions", "Guild crafters" }, { "recipes", "Recipes" }, { "cooldowns", "Cooldowns" }, { "orders", "Orders" } }, PROF_TOP, 12)
  UI.BuildBook(p, PROF_TOP)
end

local function refreshCards(p)
  local main, secondary = readProfessions()
  local slots = { main[1], main[2], secondary[1], secondary[2], secondary[3] }
  local any = false
  for i, card in ipairs(p.cards) do
    local e = slots[i]
    card.entry = e
    if e then
      any = true
      card.clickable = RL.Compat.CanOpenProfession(e.skillLine)
      card.icon:SetTexture(e.icon)
      card.name:SetText(e.name)
      if card.main then
        card.bar:SetMinMaxValues(0, math.max(1, e.max))
        card.bar:SetValue(e.rank)
        card.value:SetText(e.rank .. " / " .. e.max)
      else
        card.value:SetText(tostring(e.rank))
      end
      card:SetAlpha(card.clickable and 1 or 0.7)
      card:Paint()
      card:Show()
    else
      card:Hide()
    end
  end
  p.noProfs:SetShown(not any)
  p.profHint:SetShown(any)
  -- Recipes are only shared after a profession window was opened once.
  local unshared = RL.Recipes:Unshared()
  local need = {}
  for _, u in ipairs(unshared) do need[u.line] = true end
  for i, card in ipairs(p.cards) do
    local e = slots[i]
    if e and need[e.skillLine] then
      card.value:SetText(card.value:GetText() .. T.Color("  open", "warn"))
    end
  end
  if #unshared > 0 then
    p.profHint:SetText(T.Color("click to open  ·  open each one once to share your recipes with the guild", "warn"))
  else
    p.profHint:SetText("click to open")
  end
end

local function refreshProfs(p)
  refreshCards(p)
  refreshGuild(p)
end

-- ---------------------------------------------------------------------------
-- Raids pane: raid history, attendance, the last ready check.
-- ---------------------------------------------------------------------------
local READY_LABEL = { food = "Food", flask = "Flask", elixir = "Elixir", weapon = "Weapon", potions = "Pots" }
local READY_COLOR = { o = "ok", s = "warn", m = "bad", u = "muted" }

local raidSize -- Attendance: nil = every guild raid, or one raid format (10, 20, 40...)

local function buildRaids(p)
  buildList(p, { { "history", "History" }, { "attendance", "Attendance" }, { "ready", "Ready check" }, { "assign", "Assign" } }, 0, GUILD_ROWS)
  p.days = 30
  p.daysBtn = T.Button(p, "30 days", 70, 20, function()
    p.days = p.days == 30 and 60 or (p.days == 60 and 90 or 30)
    p.offset = 0
    UI:Refresh()
  end)
  p.daysBtn:SetPoint("RIGHT", p.viewBtns[#p.viewBtns], "LEFT", -10, 0)
  -- Attendance per raid format: all guild raids, or only 10-man, 20-man...
  p.sizeBtn = T.Button(p, "All sizes", 96, 18, function()
    local sizes = RL.Raids:Sizes(p.days)
    local nextSize = sizes[1]
    for i, n in ipairs(sizes) do
      if n == raidSize then nextSize = sizes[i + 1] end
    end
    if raidSize == nil then nextSize = sizes[1] end
    raidSize = nextSize
    p.offset = 0
    UI:Refresh()
  end)
  p.sizeBtn:SetPoint("TOPRIGHT", 0, -48)
  p.sub:SetWidth(166) -- stays left of the buttons
  p.sub:SetWordWrap(false)
end

local function sessionTip(s)
  return function(owner)
    local m = T.c.muted
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(s.name or "Raid", T.c.silver[1], T.c.silver[2], T.c.silver[3])
    GameTooltip:AddLine(date("%A %d %B, %H:%M", s.start) .. (s.stop and ("  -  " .. date("%H:%M", s.stop)) or "  (now)"), m[1], m[2], m[3])
    GameTooltip:AddLine(" ")
    for _, id in ipairs(s.order) do
      local b = s.bosses[id]
      local col = b.kills > 0 and T.c.ok or T.c.bad
      local right = b.kills > 0 and ("killed" .. (b.best and ("  " .. RL.Raids.Duration(b.best)) or "")) or (b.pulls .. " wipes")
      if b.kills > 0 and b.pulls > b.kills then right = right .. "  ·  " .. (b.pulls - b.kills) .. " wipes" end
      if b.deaths > 0 then right = right .. "  ·  " .. b.deaths .. " deaths" end
      GameTooltip:AddDoubleLine(b.name or ("Boss " .. id), right, 0.9, 0.9, 0.9, col[1], col[2], col[3])
    end
    local n, size = RL.Raids.Count(s)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(string.format("%d guild members  ·  deaths counted from members with Nemux Ledger", n), m[1], m[2], m[3], true)
    local kind = RL.Raids.Kind(s)
    local why = s.kind and "set by you" or string.format("%d of %d from the guild", n, size)
    if kind == "guild" then
      GameTooltip:AddLine("Guild raid (" .. why .. "): counts for attendance.", T.c.ok[1], T.c.ok[2], T.c.ok[3], true)
    else
      GameTooltip:AddLine("PUG (" .. why .. "): not counted for attendance.", T.c.warn[1], T.c.warn[2], T.c.warn[3], true)
    end
    GameTooltip:AddLine("Right-click: count it as " .. (kind == "guild" and "a PUG" or "a guild raid") .. ".", m[1], m[2], m[3], true)
    GameTooltip:Show()
  end
end

-- One row of Raids > Assign (see RL.Assign:Rows).
local function assignTip(d)
  return function(owner)
    local As, m, inf = RL.Assign, T.c.muted, T.c.info
    local k = As.KINDS[d.kind]
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(k.name, T.c.silver[1], T.c.silver[2], T.c.silver[3])
    if d.role == "give" then
      GameTooltip:AddLine("Target: you give it to your target. Clear: no one.", m[1], m[2], m[3], true)
      GameTooltip:AddLine("Macro: casts " .. k.name .. " on them with one key, no targeting (/click " .. k.button .. ").", m[1], m[2], m[3], true)
      if k.tell then
        GameTooltip:AddLine("It also whispers them \"" .. k.tell .. "\"; their Nemux Ledger shows who gave it.", inf[1], inf[2], inf[3], true)
      end
      GameTooltip:AddLine(k.trigger and "When they ask, a big alert counts down to NOW with a sound."
        or "When they ask, a big alert says NOW with a sound.", inf[1], inf[2], inf[3], true)
    elseif d.role == "any" then
      GameTooltip:AddLine("For dungeons and anyone: casts on your friendly target (or you) and says it in group chat.", m[1], m[2], m[3], true)
      GameTooltip:AddLine("Make it in a raid for raid chat, in a party for party chat.", inf[1], inf[2], inf[3], true)
    elseif d.role == "get" then
      GameTooltip:AddLine("Ask now: tells " .. RL.Guild.Short(d.giver) .. " to cast it now"
        .. (k.trigger and (" (or when your " .. k.trigger.name .. " ends)") or "") .. ".", m[1], m[2], m[3], true)
      GameTooltip:AddLine("Macro: " .. As:MacroBody(d.kind, "get"):gsub("\n", "  ;  "), m[1], m[2], m[3], true)
    end
    GameTooltip:Show()
  end
end

function UI.AssignRow(row, d)
  local As, G = RL.Assign, RL.Guild
  local function who(name, classFile, online)
    if not name then return T.Color("no one", "muted") end
    if G:IsMe(name) then return T.Color("you", "ok") end
    local m = G.byName[name]
    local s = G.Short(name)
    s = s:match("^(%S+)") or s
    if online == false or (m and not m.online) then return T.Color(s, "muted") end
    return T.ClassColored(s, classFile or (m and m.classFile))
  end
  local function act(k, label, fn)
    local b = row["act" .. k]
    b.action = { fn = fn }
    b:SetLabel(label)
    b:Show()
  end
  row:SetAlpha(1)
  if d.section then
    row.data = {}
    row.name:SetText(T.Color(d.section, "bronze"))
    return
  end
  local k = As.KINDS[d.kind]
  local icon = RL.Compat.SpellIcon(k.spell)
  row.name:SetText((icon and ("|T" .. icon .. ":14:14|t ") or "") .. k.name)
  row.data = { tip = assignTip(d) }
  if d.role == "give" then
    row.zone:SetText(T.Color("to  ", "muted") .. who(d.target))
    act(1, "Target", function()
      local name = As:FindMember("target")
      if name then As:Set(d.kind, name) else RL:Print("Target a guild member first.") end
    end)
    if d.target then act(2, "Clear", function() As:Set(d.kind, nil) end) end
    act(3, "Macro", function() As:MakeMacro(d.kind, "give") end)
  elseif d.role == "any" then
    row.name:SetText(row.name:GetText() .. T.Color("  (any)", "muted"))
    row.zone:SetText(T.Color("to  ", "muted") .. T.Color("your target", "silver"))
    act(3, "Macro", function() As:MakeMacro(d.kind, "any") end)
  elseif d.role == "get" then
    row.zone:SetText(T.Color("from  ", "muted") .. who(d.giver, d.classFile, d.online))
    act(1, "Ask now", function() As:Request(d.kind) end)
    act(2, "Macro", function() As:MakeMacro(d.kind, "get") end)
  else
    row.zone:SetText(who(d.giver, d.classFile, d.online) .. T.Color("  >  ", "muted") .. who(d.target))
    row:SetAlpha(d.online and 1 or 0.6)
  end
end

local function refreshRaids(p)
  local Rd = RL.Raids
  for _, row in ipairs(p.rows) do
    row:Hide(); row.data = nil
    row.act1:Hide(); row.act2:Hide(); row.act3:Hide()
    row:PlaceActs(p.view == "assign" and GCOL.rank or GCOL.ledger)
    row.name:SetWidth(196)
    row.zone:SetWidth(160)
  end
  for _, b in ipairs(p.viewBtns) do b:SetActive(b.view == p.view) end
  p.search:Hide()
  p.offline:Hide()
  p.more:SetText("")
  p.daysBtn:SetShown(p.view == "attendance")
  p.daysBtn:SetLabel(p.days .. " days")
  local sizes = Rd:Sizes(p.days)
  local found = false
  for _, n in ipairs(sizes) do if n == raidSize then found = true end end
  if not found then raidSize = nil end
  p.sizeBtn:SetShown(p.view == "attendance" and #sizes > 1)
  p.sizeBtn:SetLabel(raidSize and (raidSize .. "-man") or "All sizes")
  p.title:SetText("Raid Center")
  local kills = 0
  for _ in pairs(RL.db.guildKills) do kills = kills + 1 end
  p.sub:SetText(string.format("%d raids recorded  ·  %d boss%s down%s", #RL.db.raids, kills, kills == 1 and "" or "es",
    Rd.current and T.Color("  ·  in " .. (Rd.current.name or "a raid") .. " now", "ok") or ""))

  local list = {}
  if p.view == "history" then
    setHeaders(p, { name = "RAID", zone = "BOSSES", rank = "TIME", ledger = "DEATHS" })
    p.note:SetText("Recorded by your client while you raid. Hover a raid for each boss; right-click: guild raid or PUG.")
    p.empty:SetText("No raids recorded yet.\nEnter a raid and pull a boss: kills, wipes, times and deaths are kept here.")
    for _, s in ipairs(RL.db.raids) do
      if #s.order > 0 or s == Rd.current then list[#list + 1] = s end
    end
  elseif p.view == "attendance" then
    setHeaders(p, { name = "MEMBER", zone = "ATTENDANCE  ·  NIGHTS", rank = "LAST RAID" })
    local rows, total = Rd:Attendance(p.days, raidSize)
    list = rows
    p.note:SetText(string.format("%d guild raid night%s%s in the last %d days. PUGs (under half from the guild) don't count.",
      total, total == 1 and "" or "s", raidSize and (", " .. raidSize .. "-man") or "", p.days))
    p.empty:SetText("No raid nights in this period yet.")
  elseif p.view == "assign" then
    setHeaders(p, { name = "SPELL", zone = "WHO" })
    list = RL.Assign:Rows()
    p.note:SetText("Givers cast with their macro; the player who gets it asks with theirs. Both need Nemux Ledger.")
    p.empty:SetText("No assignments yet.\nPriests give Power Infusion, druids Innervate: assign yourself here or with /rq assign pi <name>.")
  else
    setHeaders(p, { name = "MEMBER", zone = "FOOD  ·  FLASK  ·  ELIXIR  ·  WEAPON  ·  POTS" })
    list = Rd:ReadyRows()
    local got = 0
    for _, r in ipairs(list) do if r.report then got = got + 1 end end
    p.note:SetText(Rd.ready.at > 0 and string.format("Last ready check %s  ·  %d reports. Only members with Nemux Ledger can report.",
      timeAgo(Rd.ready.at), got) or "Start a ready check: members with Nemux Ledger report their food, flask and more.")
    p.empty:SetText("No ready check yet.\nWhen a ready check starts, members with Nemux Ledger report their own consumables here.")
  end
  p.empty:SetShown(#list == 0)
  local maxOffset = math.max(0, #list - p.nRows)
  if p.offset > maxOffset then p.offset = maxOffset end

  for i, row in ipairs(p.rows) do
    local d = list[i + p.offset]
    if d then
      row.level:SetText(""); row.zone:SetText(""); row.rank:SetText(""); row.ledger:SetText("")
      row:SetAlpha(1)
      if p.view == "history" then
        row.data = { tip = sessionTip(d), session = d }
        local live = d == Rd.current
        local pug = Rd.Kind(d) == "pug"
        row.name:SetText(T.Color(date("%b %d", d.start), "muted") .. "  " .. (d.name or "Raid")
          .. T.Color("  " .. Rd.Size(d), "muted") .. (pug and T.Color("  PUG", "warn") or "")
          .. (live and T.Color("  live", "ok") or ""))
        if pug then row:SetAlpha(0.7) end
        row.zone:SetText(string.format("%s%d killed%s", "", d.kills, d.wipes > 0 and T.Color("  ·  " .. d.wipes .. " wipes", "muted") or ""))
        row.rank:SetText(RL.Raids.Duration((d.stop or math.floor(GetServerTime())) - d.start))
        row.ledger:SetText(d.deaths > 0 and T.Color(d.deaths, "bad") or T.Color("0", "muted"))
      elseif p.view == "assign" then
        UI.AssignRow(row, d)
      elseif p.view == "attendance" then
        row.data = { profile = d.key }
        row.name:SetText(d.me and T.Color("you", "ok") or (d.online and T.ClassColored(d.name, d.classFile) or T.Color(d.name, "muted")))
        local bars = math.floor(d.pct / 10 + 0.5)
        row.zone:SetText(T.Color(string.rep("||", bars), d.pct >= 75 and "ok" or (d.pct >= 40 and "warn" or "bad"))
          .. T.Color(string.rep("||", 10 - bars), "muted") .. "  " .. d.pct .. "%" .. T.Color("  " .. d.nights .. "/" .. d.total, "muted"))
        row.rank:SetText(d.last > 0 and date("%b %d", d.last) or "")
      else
        row.data = {}
        row.zone:SetWidth(400)
        row.name:SetText(d.me and T.Color("you", "ok") or T.ClassColored(d.name, d.classFile))
        if d.report then
          local parts = {}
          for _, id in ipairs(RL.Raids.READY_CHECKS) do
            local st = d.report[id] or "u"
            parts[#parts + 1] = T.Color(READY_LABEL[id], READY_COLOR[st] or "muted")
          end
          row.zone:SetText(table.concat(parts, T.Color("  ·  ", "muted")))
        else
          row.zone:SetText(T.Color(d.guild and "no report (no Nemux Ledger?)" or "not in the guild", "muted"))
          row:SetAlpha(0.6)
        end
      end
      row:Show()
    end
  end
  if #list > p.nRows then
    p.more:SetText(string.format("%d-%d of %d  ·  scroll for more", p.offset + 1, math.min(#list, p.offset + p.nRows), #list))
  end
end

-- ---------------------------------------------------------------------------
-- Settings pane
-- ---------------------------------------------------------------------------
local STYLE_LABEL = { text = "Icons with text", icons = "Icons only", off = "Hidden" }
local STYLE_NEXT = { text = "icons", icons = "off", off = "text" }
local COL_X = { solo = 172, party = 218, raid = 264, warn = 326 }

local function buildSettings(p)
  -- Left column: what the HUD checks, per mode, and when it warns.
  local title = SectionTitle(p, "Show in the HUD", 356)
  title:SetPoint("TOPLEFT", 4, -4)
  for key, label in pairs({ solo = "Solo", party = "Party", raid = "Raid", warn = "Warn" }) do
    local h = T.Text(p, 11, "muted")
    h:SetPoint("CENTER", p, "TOPLEFT", COL_X[key], -38)
    h:SetJustifyH("CENTER")
    h:SetText(label)
  end

  p.checks, p.warnSteppers = {}, {}
  for r, check in ipairs(RL.Data.CHECKS) do
    local cy = -62 - (r - 1) * 30
    if r % 2 == 0 then
      local band = p:CreateTexture(nil, "BACKGROUND")
      band:SetTexture(T.WHITE)
      band:SetVertexColor(1, 1, 1, 0.03)
      band:SetPoint("LEFT", p, "TOPLEFT", 0, cy)
      band:SetSize(360, 28)
    end
    local name = T.Text(p, 12, "silver")
    name:SetPoint("LEFT", p, "TOPLEFT", 8, cy)
    name:SetText(check.name)
    for _, m in ipairs({ "solo", "party", "raid" }) do
      local cb = Check(p, nil,
        function() return RL.charDB.readiness.track[check.id][m] end,
        function(v) RL.charDB.readiness.track[check.id][m] = v; RL.HUD:Update() end)
      cb:SetPoint("CENTER", p, "TOPLEFT", COL_X[m], cy)
      p.checks[#p.checks + 1] = cb
    end
    local st
    if check.kind == "count" then
      st = T.Stepper(p,
        function() return RL.charDB.readiness.potionMin end,
        function(v) RL.charDB.readiness.potionMin = v; RL.Readiness:Schedule() end,
        1, 40, 1, function(v) return v .. " pcs" end, 86)
    elseif check.expiring then
      st = T.Stepper(p,
        function() return RL.Readiness:WarnMinutes(check) end,
        function(v) RL.charDB.readiness.warn[check.id] = v; RL.Readiness:Schedule() end,
        1, 60, 1, function(v) return v .. " min" end, 86)
    end
    if st then
      st:SetPoint("CENTER", p, "TOPLEFT", COL_X.warn, cy)
      p.warnSteppers[#p.warnSteppers + 1] = st
    end
  end

  local bottom = -62 - (#RL.Data.CHECKS - 1) * 30 - 26
  local reset = Button(p, "Reset to default", 150, function()
    for _, check in ipairs(RL.Data.CHECKS) do
      RL.charDB.readiness.track[check.id] = { solo = check.defaults.solo, party = check.defaults.party, raid = check.defaults.raid }
    end
    wipe(RL.charDB.readiness.warn)
    RL.charDB.readiness.potionMin = 5
    RL.Readiness:Schedule()
    UI:Refresh()
    RL.HUD:Update()
  end)
  reset:SetPoint("TOPLEFT", 4, bottom)
  local foot = T.Text(p, 10, "muted")
  foot:SetPoint("TOPLEFT", 4, bottom - 28)
  foot:SetWidth(350)
  foot:SetText("Warn: how many minutes before a buff ends you get a reminder. Potions: how many you want to carry.")

  -- Window colours
  local themeTitle = SectionTitle(p, "Colour theme", 356)
  themeTitle:SetPoint("TOPLEFT", 4, bottom - 62)
  p.themeBtn = Button(p, "", 200, function()
    local list, cur = T.THEMES, RL.db.theme
    local nextId = list[1].id
    for i, th in ipairs(list) do if th.id == cur then nextId = (list[i + 1] or list[1]).id end end
    RL.db.theme = nextId
    T.ApplyTheme(nextId)
    UI:Refresh()
    if RL.HUD and RL.HUD.Update then RL.HUD:Update() end
  end)
  p.themeBtn:SetPoint("TOPLEFT", 4, bottom - 88)
  p.themeNote = T.Text(p, 10, "muted")
  p.themeNote:SetPoint("LEFT", p.themeBtn, "RIGHT", 10, 0)
  p.themeNote:SetWidth(146)
  p.themeNote:SetWordWrap(false)

  -- Right column: HUD look, reminders.
  local x, w = 384, 224
  local hudTitle = SectionTitle(p, "HUD", w)
  hudTitle:SetPoint("TOPLEFT", x, -4)
  p.styleBtn = Button(p, "", w, function()
    local hud = RL.charDB.hud
    hud.style = STYLE_NEXT[hud.style] or "text"
    UI:Refresh()
    RL.HUD:Update()
  end)
  p.styleBtn:SetPoint("TOPLEFT", x, -30)

  local opts = {
    { "Lock position", function() return RL.charDB.hud.locked end, function(v) RL.charDB.hud.locked = v end },
    { "Hide in combat", function() return RL.charDB.hud.hideInCombat end, function(v) RL.charDB.hud.hideInCombat = v; RL.HUD:Update() end },
    { "Hide HUD in towns and inns (solo)", function() return RL.charDB.hud.quietInTownSolo end, function(v) RL.charDB.hud.quietInTownSolo = v; RL.HUD:Update() end },
    { "Minimap button", function() return not RL.charDB.minimap.hide end, function(v) RL.charDB.minimap.hide = not v; RL.MinimapButton:Apply() end },
  }
  p.opts = {}
  for i, o in ipairs(opts) do
    local cb = Check(p, o[1], o[2], o[3])
    cb:SetPoint("LEFT", p, "TOPLEFT", x + 2, -68 - (i - 1) * 24)
    p.opts[#p.opts + 1] = cb
  end

  local sizeLabel = T.Text(p, 12, "silver")
  sizeLabel:SetPoint("LEFT", p, "TOPLEFT", x + 2, -170)
  sizeLabel:SetText("HUD size")
  p.sizeStepper = T.Stepper(p,
    function() return RL.charDB.hud.scale or 1 end,
    function(v) RL.charDB.hud.scale = math.floor(v * 10 + 0.5) / 10; RL.HUD:ApplyScale() end,
    0.7, 1.6, 0.1, function(v) return string.format("%.1f", v) end, 78)
  p.sizeStepper:SetPoint("RIGHT", p, "TOPLEFT", x + w, -170)
  local resetPos = Button(p, "Reset HUD position", w, function() RL.HUD:ResetPosition() end)
  resetPos:SetPoint("TOPLEFT", x, -186)

  local remTitle = SectionTitle(p, "Reminders", w)
  remTitle:SetPoint("TOPLEFT", x, -224)
  local rem = {
    { "Remind me before a buff ends", function() return RL.charDB.readiness.remind end, function(v) RL.charDB.readiness.remind = v end },
    { "Play a sound", function() return RL.charDB.readiness.remindSound end, function(v) RL.charDB.readiness.remindSound = v end },
  }
  for i, o in ipairs(rem) do
    local cb = Check(p, o[1], o[2], o[3])
    cb:SetPoint("LEFT", p, "TOPLEFT", x + 2, -258 - (i - 1) * 24)
    p.opts[#p.opts + 1] = cb
  end
  local test = Button(p, "Test reminder", w, function() RL.Readiness:TestReminder() end)
  test:SetPoint("TOPLEFT", x, -292)

  p.priceBtn = Button(p, "", w, function()
    local list, cur = RL.Compat.PRICE_SOURCES, RL.db.priceSource
    local nextId = list[1]
    for i, id in ipairs(list) do if id == cur then nextId = list[i + 1] or list[1] end end
    RL.db.priceSource = nextId
    UI:Refresh()
  end)
  p.priceBtn:SetPoint("TOPLEFT", x, -326)

  local help = T.Text(p, 10, "muted")
  help:SetPoint("TOPLEFT", x, -356)
  help:SetWidth(w)
  help:SetText("Right-click the HUD to snooze it for 15 minutes. /rq help lists all commands.")
end

local function refreshSettings(p)
  for _, cb in ipairs(p.checks) do cb:Refresh() end
  for _, cb in ipairs(p.opts) do cb:Refresh() end
  for _, s in ipairs(p.warnSteppers) do s:Refresh() end
  p.sizeStepper:Refresh()
  p.styleBtn:SetLabel("Style: " .. (STYLE_LABEL[RL.charDB.hud.style] or "?"))
  local th = T.ThemeById(RL.db.theme)
  p.themeBtn:SetLabel("Theme: " .. th.name)
  p.themeNote:SetText(th.desc)
  local src = RL.db.priceSource
  p.priceBtn:SetLabel("Prices: " .. (src == "auto" and "Auto" or (RL.Compat.PRICE_LABEL[src] or "?")))
end

-- ---------------------------------------------------------------------------
-- Boards pane: leaderboards (left) and recent guild deaths (right)
-- ---------------------------------------------------------------------------
local BOARD_ROWS = 14
local FEED_X = 318

local function boardLine(p, i, x, cols)
  local row = CreateFrame("Frame", nil, p)
  row:SetHeight(20)
  row:SetPoint("TOPLEFT", x, -68 - (i - 1) * 20)
  row:SetWidth(x == 0 and 300 or 294)
  local bg = row:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(T.WHITE)
  bg:SetVertexColor(1, 1, 1, i % 2 == 0 and 0.03 or 0)
  for key, c in pairs(cols) do
    local fs = T.Text(row, 12, c.color or "silver")
    fs:SetPoint("LEFT", c.x, 0)
    fs:SetWidth(c.w)
    fs:SetWordWrap(false)
    if c.right then fs:SetJustifyH("RIGHT") end
    row[key] = fs
  end
  return row
end

local function buildBoards(p)
  p.kind = "deaths"
  p.title = T.Text(p, 16, "silver", T.TITLE_FONT)
  p.title:SetPoint("TOPLEFT", 4, -2)
  p.title:SetText("Leaderboards")
  p.sub = T.Text(p, 11, "muted")
  p.sub:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -3)
  p.sub:SetWidth(300)
  p.sub:SetWordWrap(false)

  p.kindBtns = {}
  local x = 0
  for _, k in ipairs({ "deaths", "week", "hk" }) do
    local b = Button(p, RL.Boards.KINDS[k].label, 96, function() p.kind = k; UI:Refresh() end)
    b:SetPoint("TOPLEFT", x, -38)
    b.kind = k
    p.kindBtns[#p.kindBtns + 1] = b
    x = x + 100
  end

  -- Right column: recent guild deaths, or the guild chronicle.
  p.feedKind = "chronicle"
  p.feedBtns = {}
  for k, v in ipairs({ { "chronicle", "Chronicle" }, { "deaths", "Guild deaths" } }) do
    local b = T.Button(p, v[2], 100, 20, function() p.feedKind = v[1]; UI:Refresh() end)
    b:SetPoint("TOPLEFT", FEED_X + (k - 1) * 104, -42)
    b.kind = v[1]
    p.feedBtns[k] = b
  end

  -- Level-up alerts and the weekly report
  p.opts = {}
  local dings = Check(p, "Guild level-ups in chat",
    function() return RL.charDB.dings.alerts end, function(v) RL.charDB.dings.alerts = v end)
  dings:SetPoint("TOPLEFT", FEED_X, -4)
  local tens = Check(p, "Only every 10 levels",
    function() return RL.charDB.dings.milestonesOnly end, function(v) RL.charDB.dings.milestonesOnly = v end)
  tens:SetPoint("TOPLEFT", FEED_X, -24)
  local weekBtn = Button(p, "Weekly report", 112, function()
    RL.Export:ShowText("Weekly report", function() return RL.Weekly:FullText() end)
  end)
  weekBtn:SetPoint("TOPRIGHT", 0, 0)
  local notify = Check(p, "Remind on reset",
    function() return RL.charDB.week.notify end, function(v) RL.charDB.week.notify = v end)
  notify:SetPoint("TOPLEFT", FEED_X + 160, -24)
  p.opts = { dings, tens, notify }
  local rule = T.Rule(p, "bronze", 0.45)
  rule:SetPoint("TOPLEFT", 0, -64)
  rule:SetPoint("TOPRIGHT", 0, -64)

  p.rows, p.feed = {}, {}
  for i = 1, BOARD_ROWS do
    p.rows[i] = boardLine(p, i, 0, {
      rank = { x = 4, w = 28, color = "muted" },
      name = { x = 34, w = 200 },
      value = { x = 236, w = 58, right = true },
    })
    p.feed[i] = boardLine(p, i, FEED_X, {
      name = { x = 6, w = 124 },
      zone = { x = 134, w = 100, color = "muted" },
      when = { x = 244, w = 46, color = "muted", right = true },
    })
    local f = p.feed[i]
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
      if not self.full then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(self.full, 1, 1, 1, true)
      if self.fullWhen then GameTooltip:AddLine(self.fullWhen, T.c.muted[1], T.c.muted[2], T.c.muted[3]) end
      GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  p.empty = T.Text(p, 12, "muted")
  p.empty:SetPoint("TOPLEFT", 8, -110)
  p.empty:SetWidth(290)
  p.feedEmpty = T.Text(p, 12, "muted")
  p.feedEmpty:SetPoint("TOPLEFT", FEED_X + 8, -110)
  p.feedEmpty:SetWidth(280)
  p.feedEmpty:SetText("No deaths yet. Suspicious.")
  p.note = T.Text(p, 10, "muted")
  p.note:SetPoint("BOTTOMLEFT", 4, 0)
  p.note:SetText("Only members with Nemux Ledger are counted. 'This week' starts at the weekly reset.")
end

local WHERE_TEXT = { party = "dungeon", raid = "raid", pvp = "PvP" }

local function refreshBoards(p)
  local Bd, G = RL.Boards, RL.Guild
  for _, b in ipairs(p.kindBtns) do b:SetActive(b.kind == p.kind) end
  for _, cb in ipairs(p.opts) do cb:Refresh() end
  local list = Bd:Board(p.kind)
  local kind = Bd.KINDS[p.kind]
  if list[1] then
    p.sub:SetText(string.format("%s  ·  %s", T.Color(list[1].name, "warn"), Bd:Title(p.kind)))
  else
    p.sub:SetText(Bd:Title(p.kind) .. ": nobody yet")
  end
  for i, row in ipairs(p.rows) do
    local d = list[i]
    if d then
      row.rank:SetText(i == 1 and T.Color("#1", "warn") or ("#" .. i))
      local name = d.me and T.Color("you", "ok") or (d.online and T.ClassColored(d.name, d.classFile) or T.Color(d.name, "muted"))
      row.name:SetText(name)
      row.value:SetText(d.value)
      row:Show()
    else
      row:Hide()
    end
  end
  p.empty:SetShown(#list == 0)
  p.empty:SetText(p.kind == "hk" and "No honorable kills yet. The " .. (select(2, RL.Context:Faction()) or "guild") .. " is peaceful." or "Nobody has died. Yet.")

  for _, b in ipairs(p.feedBtns) do b:SetActive(b.kind == p.feedKind) end
  if p.feedKind == "chronicle" then
    local list = RL.Chronicle:List()
    for i, row in ipairs(p.feed) do
      local e = list[i]
      row.full, row.fullWhen = nil, nil
      if e then
        local text = RL.Chronicle:Text(e)
        row.name:SetWidth(234)
        row.name:SetText(text)
        row.zone:SetText("")
        row.when:SetText(shortAgo(e.ts))
        row.full, row.fullWhen = text, date("%d %B %Y, %H:%M", e.ts)
        row:Show()
      else
        row:Hide()
      end
    end
    p.feedEmpty:SetText("The guild's story starts here: first kills, level caps, feats, new members.")
    p.feedEmpty:SetShown(#list == 0)
    return
  end
  p.feedEmpty:SetText("No deaths yet. Suspicious.")
  local feed = Bd:Feed()
  for i, row in ipairs(p.feed) do
    local e = feed[i]
    row.full, row.fullWhen = nil, nil
    row.name:SetWidth(124)
    if e then
      local name
      if e.me then
        name = T.Color("you", "ok")
      else
        local r = G.byName[e.who]
        name = T.ClassColored(G.Short(e.who), r and r.classFile)
      end
      row.name:SetText(name .. T.Color(" #" .. (e.total or "?"), "muted"))
      local place = e.boss or e.zone or WHERE_TEXT[e.where] or ""
      row.zone:SetText(place)
      row.when:SetText(shortAgo(e.ts))
      row:Show()
    else
      row:Hide()
    end
  end
  p.feedEmpty:SetShown(#feed == 0)
end

-- ---------------------------------------------------------------------------
-- Loot pane: who got what, from Gargul / RCLootCouncil
-- ---------------------------------------------------------------------------
local LOOT_ROWS = 14
local LCOL = { when = 8, item = 66, to = 276, tag = 384, boss = 484 }

local function buildLoot(p)
  p.offset = 0
  p.title = T.Text(p, 16, "silver", T.TITLE_FONT)
  p.title:SetPoint("TOPLEFT", 4, -2)
  p.title:SetText("Loot")
  p.sub = T.Text(p, 11, "muted")
  p.sub:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -3)
  p.sub:SetWidth(600)
  p.sub:SetWordWrap(false)

  p.search = T.SearchBox(p, 200, "Player or item...", function() p.offset = 0; UI:Refresh() end)
  p.search:SetPoint("TOPLEFT", 0, -38)
  -- Items: every award. Players: who got how much. Raids: grouped by raid night.
  p.mode = "items"
  p.modeBtns = {}
  for k, v in ipairs({ { "items", "Items" }, { "players", "Players" }, { "raids", "Raids" } }) do
    local b = T.Button(p, v[2], 70, 20, function() p.mode = v[1]; p.offset = 0; UI:Refresh() end)
    b:SetPoint("TOPLEFT", 208 + (k - 1) * 74, -38)
    b.mode = v[1]
    p.modeBtns[k] = b
  end
  p.week = Check(p, "This week only",
    function() return RL.charDB.lootWeekOnly end,
    function(v) RL.charDB.lootWeekOnly = v; p.offset = 0; UI:Refresh() end)
  p.week:SetPoint("TOPRIGHT", -(p.week.label:GetStringWidth() + 12), -40) -- the label is right of the box

  local rule = T.Rule(p, "bronze", 0.45)
  rule:SetPoint("TOPLEFT", 0, -64)
  rule:SetPoint("TOPRIGHT", 0, -64)

  p.rows = {}
  for i = 1, LOOT_ROWS do
    local row = CreateFrame("Button", nil, p)
    row:SetHeight(20)
    row:SetPoint("TOPLEFT", 0, -68 - (i - 1) * 20)
    row:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(T.WHITE)
    bg:SetVertexColor(1, 1, 1, i % 2 == 0 and 0.03 or 0)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(T.WHITE)
    T.Tint(hl, "crimson", 0.18)
    for key, w in pairs({ when = 56, item = 206, to = 104, tag = 96, boss = 124 }) do
      local fs = T.Text(row, 12, (key == "when" or key == "tag" or key == "boss") and "muted" or "silver")
      fs:SetPoint("LEFT", LCOL[key], 0)
      fs:SetWidth(w)
      fs:SetWordWrap(false)
      row[key] = fs
    end
    row:SetScript("OnEnter", function(self)
      local d0 = self.data
      if d0 and d0.player then
        local m = T.c.muted
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(RL.Guild.Short(d0.to), 1, 1, 1)
        for k, e in ipairs(d0.items) do
          if k > 12 then GameTooltip:AddLine("+" .. (#d0.items - 12) .. " more", m[1], m[2], m[3]); break end
          GameTooltip:AddDoubleLine(RL.Loot:LinkFor(e) or RL.Loot:ItemName(e),
            (e.ts and e.ts > 0 and date("%d %b", math.floor(e.ts)) or "") .. "  " .. RL.Loot:TagText(e), 1, 1, 1, m[1], m[2], m[3])
        end
        GameTooltip:AddLine("Click: show only their items", m[1], m[2], m[3])
        GameTooltip:Show()
        return
      end
      if d0 and d0.header then return end
      local link = d0 and RL.Loot:LinkFor(d0)
      if not link then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(link)
      local d, m = self.data, T.c.muted
      GameTooltip:AddLine(" ")
      if d.roll then GameTooltip:AddDoubleLine("Response", d.roll, m[1], m[2], m[3], 1, 1, 1) end
      if d.votes and d.votes > 0 then GameTooltip:AddDoubleLine("Council votes", tostring(d.votes), m[1], m[2], m[3], 1, 1, 1) end
      if d.instance or d.boss then
        GameTooltip:AddDoubleLine("Where", (d.boss or "?") .. (d.instance and ("  ·  " .. d.instance) or ""), m[1], m[2], m[3], 1, 1, 1)
      end
      if d.by then GameTooltip:AddDoubleLine("Awarded by", d.by, m[1], m[2], m[3], 1, 1, 1) end
      if d.note then GameTooltip:AddLine("Note: " .. d.note, 0.9, 0.9, 0.9, true) end
      GameTooltip:AddLine("From " .. tostring(d.source) .. "  ·  Shift-click: link in chat", m[1], m[2], m[3])
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
      local d0 = self.data
      if d0 and d0.player then
        p.mode = "items"
        p.search:SetText(RL.Guild.Short(d0.to))
        p.offset = 0
        UI:Refresh()
        return
      end
      if d0 and d0.header then return end
      local link = d0 and RL.Loot:LinkFor(d0)
      if link and IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
    end)
    p.rows[i] = row
  end

  p.empty = T.Text(p, 12, "muted")
  p.empty:SetPoint("TOP", 0, -120)
  p.empty:SetWidth(520)
  p.empty:SetJustifyH("CENTER")
  p.more = T.Text(p, 10, "muted")
  p.more:SetPoint("BOTTOMRIGHT", -4, 0)
  p.note = T.Text(p, 10, "muted")
  p.note:SetPoint("BOTTOMLEFT", 4, 0)
  p.note:SetText("Players: click one to see their items  ·  read from your loot addon, Nemux Ledger never hands out loot")

  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, delta)
    p.offset = math.max(0, p.offset - delta * 3)
    UI:Refresh()
  end)
end

local function refreshLoot(p)
  local Lt, G = RL.Loot, RL.Guild
  p.week:Refresh()
  local q = p.search:GetText() or ""
  local since = RL.charDB.lootWeekOnly and RL.Boards:WeekStart() or nil
  local list = Lt:List(q, since)
  local items = #list
  for _, b in ipairs(p.modeBtns) do b:SetActive(b.mode == p.mode) end
  if p.mode == "players" then list = Lt:ByPlayer(list) elseif p.mode == "raids" then list = Lt:ByRaid(list) end
  local sources = Lt:Sources()
  if #sources > 0 then
    p.sub:SetText(string.format("%d items  ·  listening to %s", items, table.concat(sources, ", ")))
  else
    p.sub:SetText(T.Color("No loot addon found. Install RCLootCouncil or Gargul and awards show up here.", "warn"))
  end
  local maxOffset = math.max(0, #list - LOOT_ROWS)
  if p.offset > maxOffset then p.offset = maxOffset end
  for i, row in ipairs(p.rows) do
    local e = list[i + p.offset]
    row.data = e
    if e and e.player then
      local member = G.byName[G.FullName(e.to) or ""]
      row.when:SetText(date("%d %b", math.floor(e.last.ts or 0)))
      row.item:SetText(G:IsMe(e.to) and T.Color("you", "ok") or T.ClassColored(G.Short(e.to), member and member.classFile))
      row.to:SetText(T.Color(e.n .. (e.n == 1 and " item" or " items"), "silver"))
      row.tag:SetText(T.Color("MS " .. e.ms, "ok") .. T.Color("  ·  ", "muted") .. T.Color("OS " .. e.os, "warn"))
      row.boss:SetText(Lt:LinkFor(e.last) or Lt:ItemName(e.last))
      row:Show()
    elseif e and e.header then
      row.when:SetText(T.Color(date("%d %b", math.floor(e.ts - 6 * 3600)), "warn"))
      row.item:SetText(T.Color(e.instance or "Raid", "warn"))
      row.to:SetText(T.Color(e.n .. (e.n == 1 and " item" or " items"), "muted"))
      row.tag:SetText("")
      row.boss:SetText(T.Color(table.concat(e.bosses, ", "), "muted"))
      row:Show()
    elseif e then
      row.when:SetText(e.ts and e.ts > 0 and date("%d %b", math.floor(e.ts)) or "?")
      row.item:SetText((p.mode == "raids" and "   " or "") .. (Lt:LinkFor(e) or Lt:ItemName(e)))
      local member = G.byName[G.FullName(e.to)]
      row.to:SetText(G:IsMe(e.to) and T.Color("you", "ok") or T.ClassColored(G.Short(e.to), member and member.classFile))
      row.tag:SetText(Lt:TagText(e))
      row.boss:SetText(e.boss or "")
      row:Show()
    else
      row:Hide()
    end
  end
  if #list == 0 then
    p.empty:SetText(#sources == 0 and "Nothing yet." or "No loot recorded yet. Awards from your loot addon appear here.")
  end
  p.empty:SetShown(#list == 0)
  p.more:SetText(#list > LOOT_ROWS and string.format("%d-%d of %d  ·  scroll for more", p.offset + 1, math.min(#list, p.offset + LOOT_ROWS), #list) or "")
end

-- ---------------------------------------------------------------------------
-- Feats pane: small guild achievements
-- ---------------------------------------------------------------------------
local FEAT_ROWS = 14
local FCOL = { name = 8, desc = 196, you = 424, guild = 500 }

local function buildFeats(p)
  p.offset = 0
  p.title = T.Text(p, 16, "silver", T.TITLE_FONT)
  p.title:SetPoint("TOPLEFT", 4, -2)
  p.title:SetText("Feats")
  p.sub = T.Text(p, 11, "muted")
  p.sub:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -3)
  p.leaders = T.Text(p, 11, "muted")
  p.leaders:SetPoint("TOPLEFT", p.sub, "BOTTOMLEFT", 0, -3)
  p.leaders:SetWidth(380)
  p.leaders:SetWordWrap(false)
  p.alerts = Check(p, "Show guild feats in chat",
    function() return RL.charDB.feats.guildAlerts end,
    function(v) RL.charDB.feats.guildAlerts = v end)
  p.alerts:SetPoint("TOPRIGHT", -(p.alerts.label:GetStringWidth() + 12), -4) -- the label is right of the box
  p.view = "personal"
  p.viewBtns = {}
  local prev
  for _, v in ipairs({ { "goals", "Guild goals" }, { "personal", "Personal" } }) do
    local b = T.Button(p, v[2], 96, 20, function() p.view = v[1]; p.offset = 0; UI:Refresh() end)
    if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", -4, -26) end
    b.view = v[1]
    p.viewBtns[#p.viewBtns + 1] = b
    prev = b
  end

  p.head = {}
  for key, label in pairs({ name = "FEAT", desc = "HOW", you = "YOU", guild = "GUILD" }) do
    local fs = T.Text(p, 10, "muted")
    fs:SetPoint("TOPLEFT", FCOL[key], -52)
    fs:SetText(label)
    p.head[key] = fs
  end
  local rule = T.Rule(p, "bronze", 0.45)
  rule:SetPoint("TOPLEFT", 0, -65)
  rule:SetPoint("TOPRIGHT", 0, -65)

  p.rows = {}
  for i = 1, FEAT_ROWS do
    local row = CreateFrame("Frame", nil, p)
    row:SetHeight(20)
    row:SetPoint("TOPLEFT", 0, -68 - (i - 1) * 20)
    row:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    row:EnableMouse(true)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(T.WHITE)
    bg:SetVertexColor(1, 1, 1, i % 2 == 0 and 0.03 or 0)
    for key, w in pairs({ name = 184, desc = 224, you = 72, guild = 108 }) do
      local fs = T.Text(row, 12, key == "name" and "silver" or "muted")
      fs:SetPoint("LEFT", FCOL[key], 0)
      fs:SetWidth(w)
      fs:SetWordWrap(false)
      row[key] = fs
    end
    row:SetScript("OnEnter", function(self)
      local d = self.data
      if not d then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(d.def.name, T.c.silver[1], T.c.silver[2], T.c.silver[3])
      GameTooltip:AddLine(d.def.desc, T.c.muted[1], T.c.muted[2], T.c.muted[3])
      if d.holders and #d.holders > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Guild: " .. table.concat(d.holders, ", "), 0.9, 0.9, 0.9, true)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p.rows[i] = row
  end

  p.more = T.Text(p, 10, "muted")
  p.more:SetPoint("BOTTOMRIGHT", -4, 0)
  p.note = T.Text(p, 10, "muted")
  p.note:SetPoint("BOTTOMLEFT", 4, 0)
  p.note:SetPoint("RIGHT", p.more, "LEFT", -12, 0)
  p.note:SetJustifyH("LEFT")
  p.note:SetWordWrap(false)
  p.note:SetText("Each member's own addon counts their feats. Only members with Nemux Ledger show up.")

  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, delta)
    local n = p.view == "goals" and #RL.Feats.GOALS or #RL.Feats.DEFS
    p.offset = math.max(0, math.min(n - FEAT_ROWS, p.offset - delta * 3))
    UI:Refresh()
  end)
end

local function refreshFeats(p)
  local F = RL.Feats
  local holders, totals = F:Guild()
  p.sub:SetText(string.format("You have %s of %d", T.Color(F:Count(), "ok"), #F.DEFS))
  if #totals > 0 then
    local top = {}
    for i = 1, math.min(#totals, 5) do top[#top + 1] = string.format("%s %d", totals[i].name, totals[i].n) end
    p.leaders:SetText("Guild: " .. table.concat(top, "  ·  "))
  else
    p.leaders:SetText("No guild mates with Nemux Ledger seen yet.")
  end
  p.alerts:Refresh()
  for _, b in ipairs(p.viewBtns) do b:SetActive(b.view == p.view) end
  if p.view == "goals" then
    p.head.you:SetText("PROGRESS"); p.head.guild:SetText("REACHED")
    local goals = F:Goals()
    for i, row in ipairs(p.rows) do
      local g = goals[i + p.offset]
      if g then
        row.data = { def = g.def }
        row.name:SetText(g.reached and T.Color(g.def.name, "ok") or g.def.name)
        row:SetAlpha(g.reached and 1 or 0.8)
        row.desc:SetText(g.def.desc)
        row.you:SetText(T.Color(math.min(g.value, g.def.goal) .. " / " .. g.def.goal, g.reached and "ok" or "silver"))
        row.guild:SetText(g.reached and T.Color(date("%d %b", math.floor(g.reached)), "ok") or T.Color("-", "muted"))
        row:Show()
      else
        row.data = nil
        row:Hide()
      end
    end
    p.more:SetText("")
    return
  end
  p.head.you:SetText("YOU"); p.head.guild:SetText("GUILD")
  for i, row in ipairs(p.rows) do
    local def = F.DEFS[i + p.offset]
    if def then
      local when = RL.charDB.feats.earned[def.id]
      local h = holders[def.id] or {}
      row.data = { def = def, holders = h }
      row.name:SetText(when and T.Color(def.name, "ok") or def.name)
      row:SetAlpha(when and 1 or 0.75)
      row.desc:SetText(def.desc)
      row.you:SetText(when and T.Color(date("%d %b", math.floor(when)), "ok") or T.Color("-", "muted"))
      row.guild:SetText(#h > 0 and (#h == 1 and h[1] or (#h .. " members")) or T.Color("-", "muted"))
      row:Show()
    else
      row.data = nil
      row:Hide()
    end
  end
  local n = #F.DEFS
  p.more:SetText(n > FEAT_ROWS and string.format("%d-%d of %d  ·  scroll for more", p.offset + 1, math.min(n, p.offset + FEAT_ROWS), n) or "")
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------
local PANES = {
  { id = "me", label = "Me", build = buildMe, refresh = refreshMe },
  { id = "guild", label = "Guild", build = buildGuild, refresh = refreshGuild },
  { id = "profs", label = "Professions", build = buildProfs, refresh = refreshProfs },
  { id = "boards", label = "Boards", build = buildBoards, refresh = refreshBoards },
  { id = "raids", label = "Raids", build = buildRaids, refresh = refreshRaids },
  { id = "feats", label = "Feats", build = buildFeats, refresh = refreshFeats },
  { id = "loot", label = "Loot", build = buildLoot, refresh = refreshLoot },
  { id = "deaths", label = "Deaths", build = buildDeaths, refresh = refreshDeaths },
  { id = "settings", label = "Settings", build = buildSettings, refresh = refreshSettings },
}

local HEADER_H, TAB_H = 86, 26

local function savePos()
  local point, _, relPoint, x, y = win:GetPoint(1)
  RL.charDB.window.point = { point, relPoint, x, y }
end

local function build()
  win = CreateFrame("Frame", "RequiemLedgerWindow", UIParent, "BackdropTemplate")
  T.Panel(win, T.c.bg)
  win:SetSize(W, H)
  win:SetFrameStrata("HIGH")
  win:SetClampedToScreen(true)
  win:SetMovable(true)
  win:EnableMouse(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos() end)
  local p = RL.charDB.window.point
  if type(p) == "table" and p[1] then
    win:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    win:SetPoint("CENTER")
  end
  tinsert(UISpecialFrames, "RequiemLedgerWindow") -- Esc closes it

  -- Soft shadow around the window (textures may draw outside the frame).
  local shadow = win:CreateTexture(nil, "BACKGROUND", nil, -8)
  shadow:SetTexture(T.WHITE)
  shadow:SetVertexColor(0, 0, 0, 0.45)
  shadow:SetPoint("TOPLEFT", -5, 5)
  shadow:SetPoint("BOTTOMRIGHT", 5, -5)

  -- Header band: darker navy with a crimson rim on top; tabs sit on its floor.
  local header = win:CreateTexture(nil, "BACKGROUND", nil, 1)
  header:SetTexture(T.WHITE)
  T.Tint(header, "header")
  header:SetPoint("TOPLEFT", 1, -1)
  header:SetPoint("TOPRIGHT", -1, -1)
  header:SetHeight(HEADER_H - 1)
  local glow = win:CreateTexture(nil, "BACKGROUND", nil, 2)
  glow:SetTexture(T.WHITE)
  glow:SetPoint("TOPLEFT", 1, -1)
  glow:SetPoint("TOPRIGHT", -1, -1)
  glow:SetHeight(48)
  local function glowPaint()
    local c = T.c.crimson
    if glow.SetGradient and CreateColor then
      glow:SetGradient("VERTICAL", CreateColor(c[1], c[2], c[3], 0), CreateColor(c[1], c[2], c[3], 0.22))
    else
      glow:SetVertexColor(c[1], c[2], c[3], 0.08)
    end
  end
  glowPaint()
  T.OnTheme(glowPaint)
  local top = win:CreateTexture(nil, "ARTWORK")
  top:SetTexture(T.WHITE)
  T.Tint(top, "crimson")
  top:SetPoint("TOPLEFT", 1, -1)
  top:SetPoint("TOPRIGHT", -1, -1)
  top:SetHeight(2)

  local crest = win:CreateTexture(nil, "OVERLAY")
  crest:SetTexture(T.CREST)
  crest:SetSize(46, 46)
  crest:SetPoint("TOPLEFT", 12, -7)

  local title = T.Text(win, 20, "silver", T.TITLE_FONT)
  title:SetPoint("TOPLEFT", 66, -13)
  title:SetText("Nemux " .. T.Color("Ledger", "crimson"))
  T.OnTheme(function() title:SetText("Nemux " .. T.Color("Ledger", "crimson")) end)
  local sub = T.Text(win, 11, "muted")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -3)
  win.sub = sub

  local close = T.CloseButton(win, function() win:Hide() end)
  close:SetPoint("TOPRIGHT", -8, -8)

  -- Tabs: flat labels on the header floor; the open one opens into the body.
  local x = 10
  for _, def in ipairs(PANES) do
    local b = CreateFrame("Button", nil, win)
    b:SetHeight(TAB_H)
    b.text = T.Text(b, 13, "muted")
    b.text:SetPoint("CENTER", 0, 1)
    b.text:SetText(def.label)
    b:SetWidth(b.text:GetStringWidth() + 20)
    b:SetPoint("BOTTOMLEFT", win, "TOPLEFT", x, -HEADER_H)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetTexture(T.WHITE)
    b.bg:SetAllPoints()
    T.Tint(b.bg, "bg")
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetTexture(T.WHITE)
    T.Tint(b.line, "crimson")
    b.line:SetPoint("TOPLEFT", 0, 0)
    b.line:SetPoint("TOPRIGHT", 0, 0)
    b.line:SetHeight(2)
    b:SetScript("OnClick", function() UI:Show(def.id) end)
    b:SetScript("OnEnter", function(self) if activeTab ~= def.id then T.SetColor(self.text, "silver") end end)
    b:SetScript("OnLeave", function(self) if activeTab ~= def.id then T.SetColor(self.text, "muted") end end)
    tabs[def.id] = b
    x = x + b:GetWidth() + 2
  end
  -- Floor of the header, broken under the open tab (drawn in UI:Show).
  win.floorL = T.Rule(win, "bronze", 0.6)
  win.floorR = T.Rule(win, "bronze", 0.6)

  -- Footer strip behind the pane notes.
  local foot = win:CreateTexture(nil, "BACKGROUND", nil, 1)
  foot:SetTexture(T.WHITE)
  T.Tint(foot, "header", 0.7)
  foot:SetPoint("BOTTOMLEFT", 1, 1)
  foot:SetPoint("BOTTOMRIGHT", -1, 1)
  foot:SetHeight(22)
  local footRule = T.Rule(win, "bronze", 0.3)
  footRule:SetPoint("BOTTOMLEFT", foot, "TOPLEFT")
  footRule:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT")

  win:SetScript("OnHide", function() GameTooltip:Hide() end)
  win:Hide()
end

-- Prints an error once per session (chat), so testers can send it.
local reported = {}
function UI.ReportError(what, err)
  local msg = tostring(err)
  if reported[msg] then return end
  reported[msg] = true
  RL:Print("|cffd9574aError while %s:|r %s  |cff97a3bb(please send a screenshot)|r", what, msg)
  geterrorhandler()(err) -- also to BugSack / the game's error frame (and fails the offline tests)
end

local function paneFrame(def)
  local p = panes[def.id]
  if not p then
    p = CreateFrame("Frame", nil, win)
    p:SetPoint("TOPLEFT", 14, -HEADER_H - 10)
    p:SetPoint("BOTTOMRIGHT", -14, 7)
    -- A failing pane must not break the window: say what failed, keep going.
    local ok, err = pcall(def.build, p)
    if not ok then UI.ReportError("building the " .. def.label .. " tab", err) end
    p.def = def
    panes[def.id] = p
  end
  return p
end

function UI:Refresh()
  if not win or not win:IsShown() then return end
  local p = panes[activeTab]
  if p then
    local ok, err = pcall(p.def.refresh, p)
    if not ok then UI.ReportError("showing the " .. p.def.label .. " tab", err) end
  end
end

function UI:RefreshIfVisible(id)
  if win and win:IsShown() and activeTab == id then self:Refresh() end
end

-- "Requiem Forever · Alliance · v0.6.0": from the game, so any guild can use the addon.
local function subtitle()
  local _, faction = RL.Context:Faction()
  local parts = { RL.Context:GuildName() or "No guild" }
  if faction then parts[#parts + 1] = faction end
  parts[#parts + 1] = "v" .. RL.version
  return table.concat(parts, " · ")
end

function UI:Show(id)
  if not win then build() end
  win.sub:SetText(subtitle())
  activeTab = id or activeTab
  for _, def in ipairs(PANES) do
    local selected = def.id == activeTab
    local b = tabs[def.id]
    b.line:SetShown(selected)
    b.bg:SetShown(selected)
    T.SetColor(b.text, selected and "silver" or "muted")
    if selected then
      win.floorL:ClearAllPoints()
      win.floorL:SetPoint("TOPLEFT", win, "TOPLEFT", 1, -HEADER_H)
      win.floorL:SetPoint("TOPRIGHT", b, "BOTTOMLEFT", 0, 0)
      win.floorR:ClearAllPoints()
      win.floorR:SetPoint("TOPLEFT", b, "BOTTOMRIGHT", 0, 0)
      win.floorR:SetPoint("TOPRIGHT", win, "TOPRIGHT", -1, -HEADER_H)
      paneFrame(def):Show()
    elseif panes[def.id] then
      panes[def.id]:Hide()
    end
  end
  win:Show()
  if activeTab == "guild" or activeTab == "profs" then
    RL.Guild:RequestRoster()
    RL.Guild:SayHello()
  end
  self:Refresh()
end

-- Professions tab, recipes view, with an optional search text.
function UI:ShowRecipes(query)
  self:Show("profs")
  local p = panes.profs
  if not p then return end
  p.view, p.offset = "recipes", 0
  p.search:SetText(query or "")
  if not query or query == "" then p.search:SetFocus() end
  self:Refresh()
end

-- Opens a tab on one of its list views ("profs", "cooldowns").
function UI:ShowView(tab, view)
  self:Show(tab)
  local p = panes[tab]
  if not p then return end
  p.view, p.book, p.offset = view, nil, 0
  self:Refresh()
end

-- query: a player or item to search; "players" / "raids" pick the grouping.
function UI:ShowLoot(query)
  self:Show("loot")
  local p = panes.loot
  if not p then return end
  if query == "players" or query == "raids" or query == "items" then
    p.mode = query
    query = ""
  end
  if query then p.search:SetText(query) end
  p.offset = 0
  self:Refresh()
end

function UI:Toggle()
  if win and win:IsShown() then win:Hide() else self:Show() end
end

RL:On("RL_READINESS_UPDATED", function() UI:RefreshIfVisible("me") end)
RL:On("RL_CONTEXT_CHANGED", function() UI:RefreshIfVisible("me") end)
RL:On("RL_DEATHS_UPDATED", function() UI:RefreshIfVisible("deaths") end)
RL:On("SKILL_LINES_CHANGED", function() UI:RefreshIfVisible("me") end)
RL:On("UPDATE_EXHAUSTION", function() UI:RefreshIfVisible("me") end)
-- Fires on every guild addon message (dozens at login): redraw at most twice a second.
local guildRefreshPending = false
RL:On("RL_GUILD_UPDATED", function()
  if guildRefreshPending or not (win and win:IsShown()) then return end
  guildRefreshPending = true
  C_Timer.After(0.5, function()
    guildRefreshPending = false
    UI:RefreshIfVisible("guild"); UI:RefreshIfVisible("profs")
  end)
end)
RL:On("RL_RECIPES_UPDATED", function() UI:RefreshIfVisible("profs") end)
RL:On("RL_COOLDOWNS_UPDATED", function() UI:RefreshIfVisible("profs") end)
RL:On("RL_ASSIGN_UPDATED", function() UI:RefreshIfVisible("raids") end)
RL:On("RL_ORDERS_UPDATED", function() UI:RefreshIfVisible("profs") end)
RL:On("RL_PROFLINKS_UPDATED", function() UI:RefreshIfVisible("profs") end)
local bookRefreshPending = false
RL:On("ITEM_DATA_LOAD_RESULT", function()
  local p = panes.profs
  if bookRefreshPending or not (p and p.view == "book") then return end
  bookRefreshPending = true
  C_Timer.After(0.3, function() bookRefreshPending = false; UI:RefreshIfVisible("profs") end)
end)
RL:On("SKILL_LINES_CHANGED", function() UI:RefreshIfVisible("profs") end)
RL:On("TRADE_SKILL_SHOW", function() UI:RefreshIfVisible("profs") end)
RL:On("TRADE_SKILL_CLOSE", function() UI:RefreshIfVisible("profs") end)
-- Item names load later than the tooltip opens; bags change while hovering.
local function rehover()
  local row = UI.hoverRow
  if row and row:IsVisible() and GameTooltip:IsOwned(row) then
    local fn = row:GetScript("OnEnter")
    if fn then fn(row) end
  end
end
RL:On("ITEM_DATA_LOAD_RESULT", rehover)
RL:On("BAG_UPDATE_DELAYED", rehover)
RL:On("RL_FEATS_UPDATED", function() UI:RefreshIfVisible("feats") end)
RL:On("RL_BOARDS_UPDATED", function() UI:RefreshIfVisible("boards") end)
RL:On("RL_CHRONICLE_UPDATED", function() UI:RefreshIfVisible("boards") end)
RL:On("RL_RAIDS_UPDATED", function() UI:RefreshIfVisible("raids") end)
RL:On("RL_LOOT_UPDATED", function() UI:RefreshIfVisible("loot") end)
