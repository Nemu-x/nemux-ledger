-- Notify: the addon's own on-screen messages.
--   Shout  big text in the upper middle of the screen, fades out (reminders, feats, "PI NOW").
--   Toast  a small card with an icon, two lines and a click action (new craft request, Innervate).
-- These are our own frames on purpose. The game's RaidWarningFrame also holds
-- texts the game hides from addons (battleground and boss messages); when an
-- addon adds a line there, the frame's own code runs tainted and breaks on them.

local _, RL = ...
local N = {}
RL.Notify = N

N.shouts = {} -- the latest texts, newest last (for tests and /rq debug)

-- ---------------------------------------------------------------------------
-- Shout
-- ---------------------------------------------------------------------------
local SHOUT_LINES, SHOUT_SECS, SHOUT_FADE = 3, 4, 1.5
local shout, lines = nil, {}

local function buildShout()
  local T = RL.Theme
  shout = CreateFrame("Frame", "NemuxShout", UIParent)
  shout:SetSize(900, SHOUT_LINES * 30)
  shout:SetPoint("TOP", UIParent, "TOP", 0, -150)
  shout:SetFrameStrata("HIGH")
  shout.fs = {}
  for i = 1, SHOUT_LINES do
    local fs = T.Text(shout, 22, "silver", T.TITLE_FONT)
    fs:SetPoint("TOP", shout, "TOP", 0, -(i - 1) * 30)
    fs:SetJustifyH("CENTER")
    shout.fs[i] = fs
  end
  shout:SetScript("OnUpdate", function(self)
    local now, any = GetTime(), false
    for i = 1, SHOUT_LINES do
      local l = lines[i]
      local fs = self.fs[i]
      if l then
        local age = now - l.at
        if age >= SHOUT_SECS + SHOUT_FADE then
          fs:SetText("")
        else
          any = true
          fs:SetAlpha(age <= SHOUT_SECS and 1 or (1 - (age - SHOUT_SECS) / SHOUT_FADE))
        end
      end
    end
    if not any then wipe(lines); self:Hide() end
  end)
  shout:Hide()
end

-- colorKey: a theme colour ("warn", "ok", ...).
function N.Shout(text, colorKey)
  if type(text) ~= "string" or text == "" then return false end
  if not shout then buildShout() end
  table.insert(lines, 1, { text = text, color = colorKey or "warn", at = GetTime() })
  while #lines > SHOUT_LINES do table.remove(lines) end
  for i = 1, SHOUT_LINES do
    local l, fs = lines[i], shout.fs[i]
    if l then
      fs:SetText(l.text)
      RL.Theme.SetColor(fs, l.color)
      fs:SetAlpha(1)
    else
      fs:SetText("")
    end
  end
  N.shouts[#N.shouts + 1] = text
  if #N.shouts > 20 then table.remove(N.shouts, 1) end
  shout:Show()
  return true
end

-- ---------------------------------------------------------------------------
-- Toasts
-- ---------------------------------------------------------------------------
local MAX_TOASTS, TOAST_H, TOAST_GAP = 3, 46, 6
local pool = {} -- frames, in screen order

local function place()
  local n = 0
  for _, f in ipairs(pool) do
    if f:IsShown() then
      f:ClearAllPoints()
      f:SetPoint("TOP", UIParent, "TOP", 0, -240 - n * (TOAST_H + TOAST_GAP))
      n = n + 1
    end
  end
end

local function buildToast(i)
  local T = RL.Theme
  local f = CreateFrame("Button", "NemuxToast" .. i, UIParent, "BackdropTemplate")
  f:SetSize(310, TOAST_H)
  f:SetFrameStrata("HIGH")
  T.Panel(f)
  f:RegisterForClicks("AnyUp")
  f.bar = f:CreateTexture(nil, "ARTWORK") -- a coloured edge on the left
  f.bar:SetTexture(T.WHITE)
  f.bar:SetPoint("TOPLEFT", 1, -1)
  f.bar:SetPoint("BOTTOMLEFT", 1, 1)
  f.bar:SetWidth(3)
  f.icon = T.Icon(f, 32)
  f.icon:SetPoint("LEFT", 10, 0)
  f.close = T.CloseButton(f, function() f:Hide(); place() end)
  f.close:SetSize(18, 18)
  f.close:SetPoint("TOPRIGHT", -3, -3)
  f.title = T.Text(f, 13, "silver")
  f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 9, -1)
  f.title:SetPoint("RIGHT", -24, 0)
  f.text = T.Text(f, 11, "muted")
  f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.text:SetPoint("RIGHT", -10, 0)
  f:SetScript("OnClick", function(self, button)
    local fn = self.opts and self.opts.onClick
    self:Hide(); place()
    if button ~= "RightButton" and fn then pcall(fn) end
  end)
  f:SetScript("OnEnter", function(self) self.hover = true end)
  f:SetScript("OnLeave", function(self) self.hover = false; self.till = GetTime() + 3 end)
  f:SetScript("OnUpdate", function(self)
    if not self.hover and GetTime() >= (self.till or 0) then self:Hide(); place() end
  end)
  f:Hide()
  return f
end

-- The toast showing this key, if any.
function N.Find(key)
  for _, f in ipairs(pool) do
    if f:IsShown() and f.opts and f.opts.key == key then return f end
  end
end

-- opts = {
--   key      replaces a toast with the same key (one "new requests" card, not five)
--   icon     texture or file ID
--   title    first line (silver)
--   text     second line (muted)
--   hidden   a text the game hides from addons (in combat), shown as it is when title is nil
--   color    theme colour of the edge, default "info"
--   secs     how long it stays (default 6; hovering keeps it)
--   sound    play the whisper sound
--   onClick  run on a left click
-- }
function N.Toast(opts)
  local f = opts.key and N.Find(opts.key)
  if not f then
    for _, x in ipairs(pool) do if not x:IsShown() then f = x; break end end
  end
  if not f then
    if #pool < MAX_TOASTS then
      f = buildToast(#pool + 1)
      pool[#pool + 1] = f
    else
      f = pool[1] -- the oldest makes room
      table.remove(pool, 1)
      pool[#pool + 1] = f
    end
  end
  local T = RL.Theme
  f.opts = opts
  if opts.icon then f.icon.tex:SetTexture(opts.icon) end
  if opts.title then
    f.title:SetText(opts.title)
  elseif not (opts.hidden and pcall(f.title.SetText, f.title, opts.hidden)) then
    f.title:SetText("")
  end
  f.text:SetText(opts.text or "")
  local c = T.c[opts.color or "info"] or T.c.info
  f.bar:SetVertexColor(c[1], c[2], c[3], 1)
  f.icon:SetStatus(opts.color or "bronze")
  f.till = GetTime() + (opts.secs or 6)
  f.hover = false
  f:Show()
  place()
  if opts.sound and PlaySound and SOUNDKIT and SOUNDKIT.TELL_MESSAGE then pcall(PlaySound, SOUNDKIT.TELL_MESSAGE) end
  return f
end
