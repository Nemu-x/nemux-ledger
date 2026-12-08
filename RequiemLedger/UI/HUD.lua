-- HUD: a small panel that only lists what needs your attention.
--   Left-click: open the window. Right-click: snooze for 15 minutes.
--   Left-click an icon (or row) that has an item: eat / use it.
--   Drag: move (unless locked). Hover: full status in a tooltip.
-- Hidden while dead, in combat (default) and when nothing is missing.

local _, RL = ...
local HUD = RL:NewModule("HUD")
RL.HUD = HUD
local T = RL.Theme

local ROW_H, ICON = 30, 26
local frame, header, countText, okText, headerTitle, topBar, paintPanel
local rows, icons = {}, {}
local snoozeUntil = 0
local allSetUntil = 0
local lastCount = 0
local hideUseButtons

local function savePosition()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  RL.charDB.hud.point = { point, relPoint, x, y }
end

local function restorePosition()
  frame:ClearAllPoints()
  local p = RL.charDB.hud.point
  if type(p) == "table" and p[1] then
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -210, -24)
  end
end

local function makeRow(i)
  local row = CreateFrame("Frame", nil, frame)
  row:SetHeight(ROW_H)
  row.icon = T.Icon(row, ICON)
  row.icon:SetPoint("LEFT", 0, 0)
  row.title = T.Text(row, 12, "silver")
  row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 7, -1)
  row.hint = T.Text(row, 10, "muted")
  row.hint:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
  rows[i] = row
  return row
end

-- Icons style: the bare item icon, no frame around it.
local function makeIcon(i)
  local ic = CreateFrame("Frame", nil, frame)
  ic:SetSize(ICON + 4, ICON + 4)
  ic.tex = ic:CreateTexture(nil, "ARTWORK")
  ic.tex:SetAllPoints()
  ic.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  ic.timer = T.Text(ic, 10, "warn")
  ic.timer:SetPoint("TOP", ic, "BOTTOM", 0, -1)
  icons[i] = ic
  return ic
end

-- Status of every tracked check, for any tooltip (HUD and minimap button).
function HUD:AddStatusLines(tip)
  local mode = RL.Context.mode
  tip:AddLine("Checks for " .. mode, T.c.muted[1], T.c.muted[2], T.c.muted[3])
  for _, check in ipairs(RL.Data.CHECKS) do
    if RL.Readiness:IsTracked(check.id, mode) then
      local res = RL.Readiness.results[check.id]
      if res then
        local text, key = RL.Readiness:StatusLine(res)
        local c = T.c[key] or T.c.silver
        tip:AddDoubleLine(check.name, text, 0.9, 0.9, 0.9, c[1], c[2], c[3])
      end
    end
  end
  local state = HUD:State()
  if state ~= "shown" and state ~= "nothing to show" then
    tip:AddLine("HUD: " .. state, T.c.warn[1], T.c.warn[2], T.c.warn[3])
  end
end

-- Why the HUD is (not) on screen, in words. Used by tooltips and /rq report.
function HUD:State()
  local hud = RL.charDB.hud
  local ctx = RL.Context
  if hud.style == "off" then return "turned off (Settings)" end
  local snooze = snoozeUntil - GetTime()
  if snooze > 0 then
    return string.format("snoozed by right-click, %d min left (/rq hud)", math.ceil(snooze / 60))
  end
  if UnitIsDeadOrGhost("player") then return "hidden while dead" end
  if ctx.inCombat and hud.hideInCombat then return "hidden in combat (Settings)" end
  if ctx.mode == "solo" and ctx.resting and hud.quietInTownSolo then return "hidden in towns (Settings)" end
  if #RL.Readiness:Attention() == 0 then return "nothing to show" end
  return "shown"
end

local function showTooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
  GameTooltip:AddLine("Nemux Ledger", T.c.silver[1], T.c.silver[2], T.c.silver[3])
  HUD:AddStatusLines(GameTooltip)
  GameTooltip:AddLine(" ")
  local res = self.res
  if res and res.useItem then
    local name = RL.Compat.ItemName(res.useItem) or "it"
    local verb = res.check.kind == "food" and "eat " or "use "
    GameTooltip:AddLine("Click: " .. verb .. name .. " · Right-click: snooze 15 min", T.c.ok[1], T.c.ok[2], T.c.ok[3])
  else
    GameTooltip:AddLine("Click: open window · Right-click: snooze 15 min", T.c.muted[1], T.c.muted[2], T.c.muted[3])
  end
  if not RL.charDB.hud.locked then
    GameTooltip:AddLine("Drag to move", T.c.muted[1], T.c.muted[2], T.c.muted[3])
  end
  GameTooltip:Show()
end

function HUD:Snooze()
  snoozeUntil = GetTime() + 15 * 60
  RL:Print("HUD snoozed for 15 minutes. /rq hud brings it back.")
  self:Update()
  C_Timer.After(15 * 60 + 1, function() HUD:Update() end)
end

-- ---------------------------------------------------------------------------
-- Click to eat / use. A secure button is laid over each icon or row whose
-- check has an item to use (Readiness picks it, see pickItem). The buttons sit
-- on UIParent at absolute positions and are never anchored to the HUD, so the
-- HUD itself stays an ordinary frame that may move and hide in combat. They
-- are only placed out of combat; combat removes them.
-- ---------------------------------------------------------------------------
local useButtons = {}

local function makeUseButton(i)
  local b = CreateFrame("Button", "RequiemLedgerHUDUse" .. i, UIParent, "SecureActionButtonTemplate")
  -- Both: the click acts on the press or the release, as ActionButtonUseKeyDown says.
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetFrameStrata("MEDIUM")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.12)
  b:SetScript("PostClick", function(_, button, down)
    if button == "RightButton" and not down then HUD:Snooze() end
  end)
  b:SetScript("OnEnter", showTooltip)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  useButtons[i] = b
  return b
end

hideUseButtons = function()
  if InCombatLockdown() then return end
  for _, b in ipairs(useButtons) do b:Hide() end
end

-- targets: { { widget, res }, ... } for the icons/rows on screen right now.
local function placeUseButtons(targets)
  if InCombatLockdown() then return end
  local n = 0
  local uiScale = UIParent:GetEffectiveScale()
  for _, t in ipairs(targets) do
    local w, res = t[1], t[2]
    local left, top = w:GetLeft(), w:GetTop()
    if res.useItem and left and top then
      n = n + 1
      local b = useButtons[n] or makeUseButton(n)
      local k = w:GetEffectiveScale() / uiScale
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * k, top * k)
      b:SetSize(w:GetWidth() * k, w:GetHeight() * k)
      b:SetFrameLevel(frame:GetFrameLevel() + 10)
      if res.check.kind == "weapon" then
        -- A weapon oil or stone needs a target: the main hand (slot 16).
        b:SetAttribute("type1", "macro")
        b:SetAttribute("item", nil)
        b:SetAttribute("macrotext", "/use item:" .. res.useItem .. "\n/use 16")
      else
        b:SetAttribute("type1", "item")
        b:SetAttribute("macrotext", nil)
        b:SetAttribute("item", "item:" .. res.useItem)
      end
      b.res = res
      b:Show()
    end
  end
  for i = n + 1, #useButtons do useButtons[i]:Hide() end
end

function HUD:Build()
  frame = CreateFrame("Frame", "RequiemLedgerHUD", UIParent, "BackdropTemplate")
  paintPanel = T.Panel(frame, { 0.047, 0.067, 0.125, 0.92 })
  frame:SetFrameStrata("MEDIUM")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScale(RL.charDB.hud.scale or 1)

  -- Icons style shows no panel: just the icons. Runs after the theme repaint.
  T.OnTheme(function() if frame.bare then frame:SetBackdropColor(0, 0, 0, 0); frame:SetBackdropBorderColor(0, 0, 0, 0) end end)

  topBar = frame:CreateTexture(nil, "ARTWORK")
  topBar:SetTexture(T.WHITE)
  T.Tint(topBar, "crimson")
  topBar:SetPoint("TOPLEFT", 1, -1)
  topBar:SetPoint("TOPRIGHT", -1, -1)
  topBar:SetHeight(2)

  header = CreateFrame("Frame", nil, frame)
  header:SetPoint("TOPLEFT", 8, -6)
  header:SetPoint("TOPRIGHT", -8, -6)
  header:SetHeight(18)
  local crest = header:CreateTexture(nil, "ARTWORK")
  crest:SetTexture(T.CREST)
  crest:SetSize(18, 18)
  crest:SetPoint("LEFT")
  headerTitle = T.Text(header, 11, "silver", T.TITLE_FONT)
  headerTitle:SetText("LEDGER")
  headerTitle:SetPoint("LEFT", crest, "RIGHT", 5, 0)
  countText = T.Text(header, 10, "muted")
  countText:SetPoint("RIGHT")
  local rule = T.Rule(header, "crimson", 0.5)
  rule:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)
  rule:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -3)

  okText = T.Text(frame, 12, "ok", T.TITLE_FONT)
  okText:SetText("All set")

  local dragging = false
  frame:SetScript("OnDragStart", function(self)
    if not RL.charDB.hud.locked then
      dragging = true
      hideUseButtons()
      self:StartMoving()
    end
  end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePosition()
    HUD:Update() -- puts the click buttons back over the moved icons
    C_Timer.After(0.1, function() dragging = false end)
  end)
  frame:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then
      HUD:Snooze()
    elseif button == "LeftButton" and not dragging then
      RL.UI:Toggle()
    end
  end)
  frame:SetScript("OnEnter", showTooltip)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

  restorePosition()
  frame:Hide()
end

local function hideAll()
  for _, r in ipairs(rows) do r:Hide() end
  for _, ic in ipairs(icons) do ic:Hide() end
  okText:Hide()
end

function HUD:Update()
  if not frame then return end
  local guild = RL.Context:GuildName()
  headerTitle:SetText(guild and #guild <= 16 and guild:upper() or "LEDGER")
  local hud = RL.charDB.hud
  local ctx = RL.Context

  if hud.style == "off" or GetTime() < snoozeUntil or UnitIsDeadOrGhost("player")
    or (ctx.inCombat and hud.hideInCombat) then
    frame:Hide()
    hideUseButtons()
    return
  end

  -- Icons style: no panel, no title bar, only the icons.
  local bare = hud.style == "icons"
  if frame.bare ~= bare then
    frame.bare = bare
    if bare then
      frame:SetBackdropColor(0, 0, 0, 0)
      frame:SetBackdropBorderColor(0, 0, 0, 0)
    else
      paintPanel()
    end
    topBar:SetShown(not bare)
  end

  local list = RL.Readiness:Attention()
  local count = #list
  if count == 0 and lastCount > 0 then allSetUntil = GetTime() + 4 end
  lastCount = count

  hideAll()

  if count == 0 then
    if GetTime() < allSetUntil and hud.style == "text" then
      header:Show()
      countText:SetText("")
      okText:ClearAllPoints()
      okText:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 2, -8)
      okText:Show()
      frame:SetSize(150, 52)
      frame:Show()
      C_Timer.After(4.1, function() HUD:Update() end)
    else
      frame:Hide()
    end
    hideUseButtons()
    return
  end
  local targets = {}

  if hud.style == "icons" then
    header:Hide()
    local x = 8
    for i, res in ipairs(list) do
      local ic = icons[i] or makeIcon(i)
      ic:ClearAllPoints()
      ic:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -7)
      ic.tex:SetTexture(res.icon)
      ic.timer:SetText(res.status == "expiring" and RL.Readiness.FormatTime(res.left):gsub(" min", "m") or "")
      ic:Show()
      targets[#targets + 1] = { ic, res }
      x = x + ICON + 4 + 6
    end
    frame:SetSize(x + 2, ICON + 4 + 26)
  else
    header:Show()
    countText:SetText(count == 1 and "1 to check" or (count .. " to check"))
    local width = 170
    local y = -32
    for i, res in ipairs(list) do
      local row = rows[i] or makeRow(i)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
      row:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
      local kind = RL.Readiness:AttentionKind(res)
      local title, hint = RL.Readiness:Describe(res)
      row.icon.tex:SetTexture(res.icon)
      row.icon:SetStatus(T.ATTENTION_COLOR[kind])
      row.title:SetText(title)
      T.SetColor(row.title, kind == "miss" and "bad" or kind == "soon" and "warn" or "info")
      row.hint:SetText(hint or "")
      row:Show()
      targets[#targets + 1] = { row, res }
      width = math.max(width, 8 + ICON + 7 + math.max(row.title:GetStringWidth(), row.hint:GetStringWidth()) + 14)
      y = y - (ROW_H + 4)
    end
    frame:SetSize(math.min(width, 300), -y + 4)
  end
  frame:Show()
  -- Out of combat only: in combat the buttons are gone (food can't be eaten then anyway).
  if ctx.inCombat then hideUseButtons() else placeUseButtons(targets) end
end

function HUD:ResetPosition()
  RL.charDB.hud.point = nil
  if frame then restorePosition() end
end

function HUD:Unsnooze()
  snoozeUntil = 0
  self:Update()
end

function HUD:ApplyScale()
  if frame then
    frame:SetScale(RL.charDB.hud.scale or 1)
    self:Update()
  end
end

function HUD:OnLogin()
  self:Build()
end

RL:On("RL_READINESS_UPDATED", function() HUD:Update() end)
RL:On("RL_CONTEXT_CHANGED", function() HUD:Update() end)
RL:On("PLAYER_DEAD", function() HUD:Update() end)
RL:On("PLAYER_ALIVE", function() HUD:Update() end)
RL:On("PLAYER_UNGHOST", function() HUD:Update() end)
