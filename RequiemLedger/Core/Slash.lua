-- Slash commands: /rq and /requiem

local _, RL = ...
local Compat = RL.Compat

local HELP = {
  "/rq — open or close the window",
  "/rq hud — show the HUD again (after a snooze or if it was hidden)",
  "/rq hud reset — move the HUD back to its default place",
  "/rq buffs — list your buffs with spell IDs",
  "/rq learn food|flask|elixir — teach the addon the buff you just got",
  "/rq learn on|off|show|clear — learn mode for testers",
  "/rq death — preview a death phrase (not counted)",
  "/rq report — tester report to copy (Ctrl+C) and send",
  "/rq diag — short technical info in chat",
  "/rq guild — the Guild tab",
  "/rq demo — a made-up guild for screenshots (nothing is saved or sent); again to go back",
  "/rq demo raid — a raid night in a minute (pulls, deaths, loot) to see the Raids and Loot tabs",
  "/rq map — guild map status (who is where) · /rq map on|off — the dots · /rq map share off — stop sending your position",
  "/rq profile <name> — a guild member's profile (yours without a name)",
  "/rq profs — your professions (click one to open it) and guild crafters",
  "/rq recipes [name] — search guild recipes",
  "/rq orders — crafting requests (yours and the ones you can craft)",
  "/rq cd — profession cooldowns (yours, your alts', the guild's)",
  "/rq feats — the Feats tab",
  "/rq boards — leaderboards, the guild chronicle and recent guild deaths",
  "/rq raids — raid history, attendance and the last ready check",
  "/rq assign pi|inn <name>|target|off — you give Power Infusion / Innervate to that guild mate",
  "/rq pi [ap|seconds] — ask your priest for Power Infusion (ap: right after Arcane Power); /rq inn — Innervate (/rq inn test: see its popup)",
  "/rq price auto|auctionator|tsm — where recipe prices come from",
  "/rq week — weekly guild report to copy into Discord",
  "/rq loot [player or item] — the loot log (from Gargul / RCLootCouncil); /rq loot players or raids to group it",
  "/rq ignore <shift-click item> — never count it as an elixir/flask; /rq ignore lists; /rq unignore <item>",
  "/rq track — show the recipe tracker; /rq track clear — stop tracking",
  "/rq watch — spell icons that glow when ready · /rq watch add|remove <name, ID or shift-click> · /rq watch test · /rq watch debug",
}

local function diag()
  RL:Print("Version %s · client %s · interface %s", RL.version, (GetBuildInfo()), select(4, GetBuildInfo()) or "?")
  RL:Print("Mode: %s · combat: %s · resting: %s · max level: %s",
    RL.Context.mode, tostring(RL.Context.inCombat), tostring(RL.Context.resting), tostring(RL.Context:IsMaxLevel()))
  RL:Print("Buffs readable: %s · auras secret now: %s", tostring(not RL.Readiness.restricted), tostring(Compat.AurasRestricted()))
  local apis = { "C_UnitAuras.GetAuraDataByIndex", "C_Item.GetItemSpell", "C_Item.GetItemCount", "C_Container.GetItemCooldown",
    "GetWeaponEnchantInfo", "C_Secrets.ShouldAurasBeSecret", "issecretvalue", "C_ChatInfo.SendAddonMessage",
    "C_TradeSkillUI.OpenTradeSkill", "C_TradeSkillUI.GetTradeSkillListLink", "SetItemRef",
    "C_GuildInfo.QueryGuildMemberRecipes", "GetGuildMemberRecipes" }
  local missing = {}
  for _, a in ipairs(apis) do if not Compat.Has(a) then missing[#missing + 1] = a end end
  RL:Print("Missing APIs: %s", #missing == 0 and "none" or table.concat(missing, ", "))
  local bag = RL.Readiness.results.sleepingbag
  RL:Print("Sleeping Bag: %s", bag and bag.status or "?")
  local _, sid = Compat.ItemSpell(RL.Data.SLEEPING_BAG_ITEM)
  RL:Print("Sleeping Bag item spell: %s", tostring(sid))
end

SLASH_REQUIEMLEDGER1 = "/rq"
SLASH_REQUIEMLEDGER2 = "/requiem"
SlashCmdList.REQUIEMLEDGER = function(msg)
  local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local rawRest = (msg or ""):match("^%s*%S*%s*(.-)%s*$") or "" -- spell names and links keep their case
  if cmd == "" then
    RL.UI:Toggle()
  elseif cmd == "help" or cmd == "?" then
    for _, line in ipairs(HELP) do RL:Print(line) end
  elseif cmd == "hud" then
    if rest == "reset" then
      RL.HUD:ResetPosition()
      RL:Print("HUD moved back to its default place.")
    else
      if RL.charDB.hud.style == "off" then RL.charDB.hud.style = "text" end
      RL.HUD:Unsnooze()
      RL.Readiness:Evaluate()
      RL:Print("HUD is on. It only appears when something needs your attention.")
    end
  elseif cmd == "buffs" then
    RL.Learn:ListBuffs()
  elseif cmd == "learn" then
    if rest == "on" then RL.Learn:SetEnabled(true)
    elseif rest == "off" then RL.Learn:SetEnabled(false)
    elseif rest == "show" then RL.Learn:Show()
    elseif rest == "clear" then RL.Learn:Clear()
    else RL.Learn:Mark(rest) end
  elseif cmd == "death" then
    RL.Deaths:Preview()
  elseif cmd == "report" or cmd == "export" then
    RL.Export:Show()
  elseif cmd == "map" then
    local M = RL.Map
    if rest == "share off" then M:SetShare(false); RL:Print("Your position is no longer sent to the guild.")
    elseif rest == "share on" or rest == "share" then M:SetShare(true); RL:Print("Your position goes to the guild (not from instances).")
    elseif rest == "on" or rest == "off" then
      M:SetShow(rest == "on")
      RL:Print("Guild mates on the world map: %s (%d known now).", rest, M:Count())
    else
      M:Status()
    end
  elseif cmd == "demo" then
    if rest == "raid" then RL.Demo:SimRaid() else RL.Demo:Toggle() end
  elseif cmd == "profile" or cmd == "who" then
    local name = rest ~= "" and rest or nil
    if not name then
      for _, m in ipairs(RL.Guild.members) do if RL.Guild:IsMe(m.name) then name = m.name end end
    end
    if name then RL.UI.ShowProfile(name) else RL:Print("Profiles need a guild.") end
  elseif cmd == "guild" then
    RL.UI:Show("guild")
  elseif cmd == "profs" or cmd == "prof" or cmd == "professions" then
    RL.UI:Show("profs")
  elseif cmd == "orders" or cmd == "order" then
    RL.UI:ShowView("profs", "orders")
  elseif cmd == "cd" or cmd == "cds" or cmd == "cooldowns" then
    RL.UI:ShowView("profs", "cooldowns")
  elseif cmd == "recipes" or cmd == "recipe" or cmd == "craft" then
    RL.UI:ShowRecipes(rest)
  elseif cmd == "ignore" or cmd == "unignore" then
    local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)$"))
    if id then
      RL.Readiness:Ignore(id, cmd == "ignore")
      RL:Print("%s %s.", Compat.ItemName(id) or ("Item " .. id), cmd == "ignore" and "is ignored now" or "counts again")
    else
      local names = {}
      for itemID, name in pairs(RL.db.ignoreItems or {}) do names[#names + 1] = (type(name) == "string" and name or "Item") .. " (" .. itemID .. ")" end
      RL:Print("Ignored by you: %s. Built in: Noggenfogger, Water Breathing/Walking, Detect elixirs, Giant Growth, Catseye, Poison Resistance.",
        #names > 0 and table.concat(names, ", ") or "nothing")
      RL:Print("To ignore an item: /rq ignore then shift-click it.")
    end
  elseif cmd == "loot" then
    RL.UI:ShowLoot(rest)
  elseif cmd == "week" or cmd == "weekly" then
    RL.Export:ShowText("Weekly report", function() return RL.Weekly:FullText() end)
  elseif cmd == "track" then
    if rest == "clear" then RL.Tracker:Clear(); RL:Print("Tracking stopped.") else RL.Tracker:Show() end
  elseif cmd == "watch" or cmd == "w" then
    local W = RL.Watch
    local sub, arg = rawRest:match("^(%S*)%s*(.-)$")
    sub = (sub or ""):lower()
    if sub == "add" or sub == "remove" or sub == "del" then
      local id = W:Find(arg)
      if not id then
        RL:Print("No spell \"%s\". Use its exact name, its spell ID, or shift-click it from your spellbook.", arg)
      elseif sub == "add" then
        W:Add(id); RL:Print("Watching %s. /rq watch to change how it shows.", C_Spell.GetSpellName(id) or id)
      else
        W:Remove(id); RL:Print("Stopped watching %s.", C_Spell.GetSpellName(id) or id)
      end
    elseif sub == "test" then W:Test()
    elseif sub == "debug" then W:Debug()
    elseif sub == "unlock" or sub == "move" then W:SetLocked(false); RL:Print("Drag the green box, right-click it to lock.")
    elseif sub == "lock" then W:SetLocked(true)
    elseif sub == "reset" then
      W:ResetPosition()
      RL:Print("Spell watch icons moved back under the middle of the screen.")
    else
      W:ToggleConfig()
    end
  elseif cmd == "raids" or cmd == "raid" then
    RL.UI:Show("raids")
  elseif cmd == "assign" or cmd == "assignments" then
    local kind, who = rest:match("^(%S+)%s*(.-)$")
    if kind == "innervate" then kind = "inn" end
    if not kind or not RL.Assign.KINDS[kind] then
      RL.UI:ShowView("raids", "assign")
    elseif who == "" or who == "off" or who == "none" or who == "clear" then
      RL.Assign:Set(kind, nil)
    else
      local name = RL.Assign:FindMember(who)
      if name then RL.Assign:Set(kind, name)
      else RL:Print("No guild member \"%s\". Use a name from the guild roster, or target them and type: /rq assign %s target", who, kind) end
    end
  elseif (cmd == "inn" or cmd == "innervate") and rest == "test" then
    RL.Assign:TestPopup("inn")
  elseif cmd == "pi" or cmd == "inn" or cmd == "innervate" then
    RL.Assign:Request(cmd == "pi" and "pi" or "inn", rest ~= "" and rest or nil)
  elseif cmd == "price" or cmd == "prices" then
    if Compat.PRICE_LABEL[rest] then RL.db.priceSource = rest end
    local have = Compat.PriceAddons()
    RL:Print("Prices: %s. Loaded: Auctionator %s, TSM %s.", Compat.PRICE_LABEL[RL.db.priceSource] or "?",
      have.auctionator and "yes" or "no", have.tsm and "yes" or "no")
  elseif cmd == "boards" or cmd == "top" then
    RL.UI:Show("boards")
  elseif cmd == "feats" or cmd == "feat" then
    RL.UI:Show("feats")
  elseif cmd == "diag" then
    diag()
  elseif cmd == "debug" then
    RL.charDB.debug = not RL.charDB.debug
    RL:Print("Debug messages %s.", RL.charDB.debug and "on" or "off")
  else
    RL:Print("Unknown command. Type /rq help.")
  end
end
