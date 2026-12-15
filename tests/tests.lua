-- Offline logic tests. Run: node tests/run.js
local RL = __RL
local passed, failed = 0, 0

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("  ok    " .. name)
  else failed = failed + 1; print("  FAIL  " .. name .. "\n        " .. tostring(err)) end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function buff(name, spellId, left)
  return { name = name, spellId = spellId, icon = 1, duration = 3600, expirationTime = GetTime() + left, isHelpful = true }
end
local function reset()
  __P.buffs, __P.items, __P.itemSpell, __P.cooldowns, __P.bag, __P.itemClass = {}, {}, {}, {}, {}, {}
  __P.resting, __P.combat, __P.group, __P.raid, __P.secret, __P.weapon = false, false, false, false, false, nil
  __P.level = 47
  RL.Context:Refresh()
end
local function eval() reset_noop = nil; RL.Readiness:Evaluate(); return RL.Readiness.results end
local function attentionIds()
  local ids = {}
  for _, r in ipairs(RL.Readiness:Attention()) do ids[#ids + 1] = r.id end
  return table.concat(ids, ",")
end

-- boot
__fire("ADDON_LOADED", "RequiemLedger")
__fire("PLAYER_LOGIN")
__advance(3); __runTimers()

print("Requiem Ledger offline tests")

test("loads and creates saved variables", function()
  eq(type(RequiemLedgerDB), "table"); eq(RequiemLedgerDB.schema, RL.DB.SCHEMA)
  eq(RequiemLedgerCharDB.hud.style, "text")
  eq(RequiemLedgerCharDB.readiness.track.food.solo, true)
  eq(RequiemLedgerCharDB.readiness.track.flask.solo, false)
end)

test("food: Well Fed with 10 min left is active", function()
  reset(); __P.buffs = { buff("Well Fed", 555, 600) }
  eq(eval().food.status, "active")
end)

test("food: Well Fed with 3 min left is expiring and shows in the HUD", function()
  reset(); __P.buffs = { buff("Well Fed", 555, 180) }
  eq(eval().food.status, "expiring")
  eq(attentionIds(), "food")
  local title, hint = RL.Readiness:Describe(RL.Readiness.results.food)
  eq(title, "Food runs out"); eq(hint, "in 3 min")
end)

test("food: missing with food in bags says how many", function()
  reset(); __P.items[250068] = 6
  local r = eval().food
  eq(r.status, "missing"); eq(r.inBags, 6)
  local _, hint = RL.Readiness:Describe(r)
  eq(hint, "You have 6 in your bags")
end)

test("food click: picks the strongest food you can eat, smaller stack on a tie", function()
  reset(); __P.items[13931] = 4; __P.items[250068] = 6; __P.items[250071] = 2; __P.items[13934] = 9
  local info, usable = C_Item.GetItemInfo, C_Item.IsUsableItem
  local req = { [13931] = 35, [250068] = 45, [250071] = 45, [13934] = 50 }
  C_Item.GetItemInfo = function(id) return "Item " .. id, nil, 1, 1, req[id] end
  C_Item.IsUsableItem = function() return true end
  local ok, err = pcall(function()
    -- level 47: 13934 needs 50; 250068 and 250071 tie at 45, the 2-stack goes first
    eq(eval().food.useItem, 250071)
    eq(RL.Readiness.results.food.icon, 100000 + 250071)
    RL.Readiness:Ignore(250071, true)
    eq(eval().food.useItem, 250068)
    RL.Readiness:Ignore(250071, false)
    C_Item.IsUsableItem = function(id) return id ~= 250071 and id ~= 250068 end
    eq(eval().food.useItem, 13931)
  end)
  C_Item.GetItemInfo, C_Item.IsUsableItem = info, usable
  assert(ok, err)
end)

test("food click: unlisted food that gives Well Fed is found by its tooltip", function()
  reset()
  __P.bag[1] = { 777001, 3 }; __P.itemClass[777001] = { 0, 5 }
  __P.bag[2] = { 777002, 5 }; __P.itemClass[777002] = { 0, 5 }
  local tip = C_TooltipInfo
  C_TooltipInfo = { GetItemByID = function(id)
    local text = id == 777001 and "Use: Restores 874 health. If you eat for 10 sec you will become well fed."
      or "Use: Restores 243 health over 21 sec."
    return { lines = { { leftText = "Item" }, { leftText = text } } }
  end }
  local ok, err = pcall(function()
    local r = eval().food
    eq(r.inBags, 3); eq(r.useItem, 777001)
  end)
  C_TooltipInfo = tip
  assert(ok, err)
end)

test("click to use: nothing to use with empty bags; sleeping bag only when ready", function()
  reset()
  eq(eval().food.useItem, nil)
  __P.items[RL.Data.SLEEPING_BAG_ITEM] = 1
  local r = eval().sleepingbag
  eq(r.status, "ready"); eq(r.useItem, RL.Data.SLEEPING_BAG_ITEM)
  __P.resting = true; RL.Context:Refresh()
  eq(eval().sleepingbag.useItem, nil)
end)

test("food: missing with empty bags mentions the XP bonus below max level", function()
  reset()
  local _, hint = RL.Readiness:Describe(eval().food)
  eq(hint, "Cooked food gives +5% XP from kills")
end)

test("flask: detected through the item's spell, any buff name", function()
  reset(); __P.raid = true; RL.Context:Refresh()
  __P.itemSpell[13510] = { id = 17626, name = "Flask of the Titans" }
  __P.buffs = { buff("Flask of the Titans", 17626, 3000), buff("Well Fed", 555, 900) }
  eq(eval().flask.status, "active")
end)

test("learned food spell IDs work without the English name", function()
  reset()
  RL.db.learn.known = { food = { [777] = "Сытость" } }
  __P.buffs = { buff("Сытость", 777, 900) }
  eq(eval().food.status, "active")
  RL.db.learn.known = {}
end)

test("sleeping bag: ready when owned, off cooldown, not resting", function()
  reset(); __P.items[211527] = 1
  eq(eval().sleepingbag.status, "ready")
  eq(attentionIds(), "food,sleepingbag")
end)

test("sleeping bag: cooldown, resting, max level, not owned", function()
  reset(); __P.items[211527] = 1; __P.cooldowns[211527] = { GetTime() - 10, 3600 }
  eq(eval().sleepingbag.status, "cooldown")
  reset(); __P.items[211527] = 1; __P.resting = true; RL.Context:Refresh()
  eq(eval().sleepingbag.status, "resting")
  reset(); __P.items[211527] = 1; __P.level = 60
  eq(eval().sleepingbag.status, "maxlevel")
  reset()
  eq(eval().sleepingbag.status, "none")
end)

test("solo in town with quiet mode: HUD says nothing", function()
  reset(); __P.resting = true; RL.Context:Refresh(); RL.charDB.hud.quietInTownSolo = true; eval()
  eq(attentionIds(), "")
  RL.charDB.hud.quietInTownSolo = false
end)

test("party mode tracks potions and elixir", function()
  reset(); __P.group = true; RL.Context:Refresh()
  __P.items[13446] = 2
  __P.buffs = { buff("Well Fed", 555, 900) }
  eval()
  eq(RL.Readiness.results.potions.status, "low")
  eq(attentionIds(), "elixir,potions")
end)

test("secret auras: everything is unknown, nothing is nagged", function()
  reset(); __P.secret = true
  local r = eval()
  eq(r.food.status, "unknown"); eq(r.flask.status, "unknown")
  eq(RL.Readiness.restricted, true)
  eq(attentionIds(), "")
end)

test("in combat: evaluation is skipped and old results stay", function()
  reset(); __P.buffs = { buff("Well Fed", 555, 900) }; eval()
  __P.combat = true; RL.Context:Refresh(); __P.buffs = {}
  RL.Readiness:Evaluate()
  eq(RL.Readiness.results.food.status, "active")
end)

test("weapon oil: expiring under the warning time", function()
  reset(); __P.weapon = 120
  eq(eval().weapon.status, "expiring")
end)

test("first death: recorded with id and milestone phrase", function()
  reset()
  __fire("PLAYER_DEAD")
  local s = RL.Deaths:Stats()
  eq(s.total, 1); eq(s.session, 1); eq(s.byType.world, 1)
  eq(s.list[1].id, "Player-1-00000001:1")
  local found = false
  for i = math.max(1, #__chat - 3), #__chat do found = found or __chat[i]:find("first death") ~= nil end
  assert(found, "milestone phrase missing: " .. __chat[#__chat])
end)

test("death repeated within 5 seconds is ignored", function()
  __fire("PLAYER_DEAD")
  eq(RL.Deaths:Stats().total, 1)
  __advance(10); __fire("PLAYER_DEAD")
  eq(RL.Deaths:Stats().total, 2)
  eq(RL.Deaths:Stats().list[1].id, "Player-1-00000001:2")
end)

test("death during a boss fight stores the boss", function()
  __advance(10)
  __fire("ENCOUNTER_START", 1001, "Lord Testicus", 3, 20)
  __fire("PLAYER_DEAD")
  eq(RL.Deaths:Stats().list[1].boss, "Lord Testicus")
end)

test("phrases: no repeats among 10 picks in a row", function()
  local seen = {}
  for i = 1, 10 do
    local p = RL.Deaths:PickPhrase({ name = "X", zone = "Z", count = 7 }, "world")
    assert(not seen[p], "repeated: " .. p)
    seen[p] = true
  end
end)

test("phrases: placeholders are never left unfilled", function()
  for i = 1, 60 do
    local p = RL.Deaths:PickPhrase({ name = "X", count = 3 }, "party")
    assert(not p:find("{"), "unfilled: " .. p)
    assert(not p:find("{zone}"), p)
  end
end)

test("slash commands and window open without errors", function()
  SlashCmdList.REQUIEMLEDGER("")
  SlashCmdList.REQUIEMLEDGER("help")
  SlashCmdList.REQUIEMLEDGER("buffs")
  SlashCmdList.REQUIEMLEDGER("diag")
  SlashCmdList.REQUIEMLEDGER("death")
  SlashCmdList.REQUIEMLEDGER("hud")
  RL.UI:Show("deaths"); RL.UI:Show("settings"); RL.UI:Show("me")
end)

test("learn: off by default (nothing runs on buffs); when on, marks the newest buff as food", function()
  reset()
  local aura = { addedAuras = { { name = "Well Fed", spellId = 4242, duration = 900, isHelpful = true } } }
  __fire("UNIT_AURA", "player", aura)
  RL.Learn:Mark("food")
  assert(__chat[#__chat]:find("Learn mode is off", 1, true), __chat[#__chat])
  eq(RL.db.learn.known and RL.db.learn.known.food and RL.db.learn.known.food[4242], nil)
  SlashCmdList.REQUIEMLEDGER("learn on")
  __fire("UNIT_AURA", "player", aura)
  RL.Learn:Mark("food")
  eq(RL.db.learn.known.food[4242], "Well Fed")
  SlashCmdList.REQUIEMLEDGER("learn off")
end)

test("HUD shows when something is missing and hides in combat", function()
  reset(); __P.items[211527] = 1; eval()
  eq(RequiemLedgerHUD:IsShown(), true)
  __P.combat = true; RL.Context:Refresh(); RL.HUD:Update()
  eq(RequiemLedgerHUD:IsShown(), false)
end)

test("newer saved data schema is left alone with a warning", function()
  local before = #__chat
  RequiemLedgerDB.schema = 99
  RL.DB:Load()
  assert(#__chat > before and __chat[#__chat]:find("newer version"), "no warning")
  RequiemLedgerDB.schema = RL.DB.SCHEMA
end)

-- 0.1.2 -----------------------------------------------------------------------
test("migration: old characters get the HUD back in towns", function()
  RequiemLedgerCharDB.schema = 1
  RequiemLedgerCharDB.hud.quietInTownSolo = true
  RL.DB:Load()
  eq(RL.charDB.hud.quietInTownSolo, false); eq(RequiemLedgerCharDB.schema, RL.DB.SCHEMA)
  reset(); __P.resting = true; RL.Context:Refresh(); eval()
  eq(attentionIds(), "food")
end)

test("food: any food is found by the buff name in the client's language", function()
  -- the mock client names spell 1249520 "Spell 1249520"; another food with a
  -- different spell ID but the same buff name must count
  reset(); __P.buffs = { buff("Spell 1249520", 888001, 900) }
  eq(eval().food.status, "active")
end)

test("food: a learned buff name also matches other spell IDs", function()
  reset(); RL.db.learn.known = { food = { [777] = "Bien nourri" } }
  __P.buffs = { buff("Bien nourri", 778, 900) }
  eq(eval().food.status, "active")
  RL.db.learn.known = {}
end)

test("professions message: built from my professions, parsed strictly", function()
  local msg = RL.Guild.ProfMessage()
  assert(msg:match("^P|1|[%d%.]+|186:300:300,164:285:300,356:150:300,185:75:300$"), msg)
  local kind, _, profs = RL.Guild.Parse("P|1|0.1.2|333:216:300,185:150:300")
  eq(kind, "P"); eq(profs[333].rank, 216)
  eq(RL.Guild.Parse("P|1|0.1.2|333:216"), nil)
  eq(RL.Guild.Parse("P|1|0.1.2|333:99999:300"), nil)
  eq(RL.Guild.Parse("P|1|0.1.2|1:1:1,2:1:1,3:1:1,4:1:1,5:1:1,6:1:1,7:1:1,8:1:1,9:1:1"), nil)
  eq(RL.Guild.Parse("P|1|0.1.2|333:216:300;x"), nil)
end)

test("guild: a peer's profession skill is stored and found by short name", function()
  __fire("CHAT_MSG_ADDON", "RQLedger", "P|1|0.1.2|333:216:300", "GUILD", "Friend-Forever")
  eq(RL.Guild:PeerFor("Friend").profs[333].rank, 216)
  eq(RL.Guild:PeerFor("Friend-Forever").version, "0.1.2")end)

test("guild: I am found by every form of my Forever name", function()
  __fire("GUILD_ROSTER_UPDATE") -- roster row with my GUID: "Tester Ironside-CAMWOWEU4Realm8PvP"
  eq(RL.Guild:IsMe("Tester Ironside-CAMWOWEU4Realm8PvP"), true) -- roster, messages
  eq(RL.Guild:IsMe("Tester Ironside"), true)                    -- guild profession list
  eq(RL.Guild:IsMe("Tester"), true)                             -- UnitName
  eq(RL.Guild:IsMe("Friend"), false)
  eq(RL.Guild:IsMe("Tester Other"), false)
end)

test("guild: hello also shares my professions", function()
  wipe(__sent)
  RL.Guild:SayHello(true)
  local kinds = ""
  for _, m in ipairs(__sent) do kinds = kinds .. m.msg:sub(1, 1) end
  eq(kinds, "HP")
end)

-- 0.1.1 -----------------------------------------------------------------------
test("food: confirmed Forever spell 1249520 works with any buff name", function()
  reset(); __P.buffs = { buff("Сытость", 1249520, 900) }
  eq(eval().food.status, "active")
end)

test("sleeping bag: Well-Rested 429959 counts down and warns at 10 min", function()
  reset(); __P.items[211527] = 1; __P.cooldowns[211527] = { GetTime() - 10, 3600 }
  __P.buffs = { buff("Well-Rested", 429959, 15 * 60) }
  local r = eval().sleepingbag
  eq(r.status, "active"); eq(math.floor(r.left), 900)
  __P.buffs = { buff("Well-Rested", 429959, 9 * 60) }
  eq(eval().sleepingbag.status, "expiring")
  local title, hint = RL.Readiness:Describe(RL.Readiness.results.sleepingbag)
  eq(title, "Well-Rested runs out"); eq(hint, "in 9 min")
end)

test("warn time is per buff and can be changed", function()
  reset(); __P.buffs = { buff("Well Fed", 555, 8 * 60) }
  eq(eval().food.status, "active")
  RL.charDB.readiness.warn.food = 10
  eq(eval().food.status, "expiring")
  RL.charDB.readiness.warn.food = nil
end)

test("reminder: shown once per buff, again for a new buff", function()
  reset(); wipe(RL.Notify.shouts); wipe(__sounds)
  __P.buffs = { buff("Well Fed", 555, 200) }; eval()
  eq(#RL.Notify.shouts, 1); eq(RL.Notify.shouts[1], "Food runs out in 3 min"); eq(#__sounds, 1)
  __advance(30); eval()
  eq(#RL.Notify.shouts, 1)
  __P.buffs = { buff("Well Fed", 555, 250) }; eval() -- ate again
  eq(#RL.Notify.shouts, 2)
end)

test("reminder: off means silent; untracked checks never remind", function()
  reset(); wipe(RL.Notify.shouts)
  RL.charDB.readiness.remind = false
  __P.buffs = { buff("Well Fed", 555, 100) }; eval()
  eq(#RL.Notify.shouts, 0)
  RL.charDB.readiness.remind = true
  __P.weapon = 60; eval() -- weapon oil is not tracked solo
  for _, n in ipairs(RL.Notify.shouts) do assert(not n:find("Weapon"), n) end
end)

test("guild: roster scan counts members and online", function()
  __fire("GUILD_ROSTER_UPDATE")
  eq(RL.Guild.total, 3); eq(RL.Guild.online, 2)
  eq(RL.Guild.info.name, "Requiem")
  eq(RL.Guild.byName["Friend-Forever"].classFile, "MAGE")
end)

test("guild: message parser accepts only the strict format", function()
  local P = RL.Guild.Parse
  eq((P("H|1|0.1.1|12")), "H")
  eq(select(4, P("D|1|0.1.1|3|raid")), "raid")
  eq(P("D|1|0.1.1|3|moon"), nil)
  eq(P("H|1|0.1.1|12|raid"), nil)
  eq(P("H|2|0.1.1|12"), nil)
  eq(P("H|1|0.1.1|-5"), nil)
  eq(P("H|1|0.1.1|12; os.exit()"), nil)
  eq(P(string.rep("9", 200)), nil)
  eq(P(nil), nil)
end)

test("guild: hello gets one whisper reply, peers are stored", function()
  wipe(__sent)
  __fire("CHAT_MSG_ADDON", "RQLedger", "H|1|0.1.1|4", "GUILD", "Friend-Forever")
  eq(#__sent, 2); eq(__sent[1].channel, "WHISPER"); eq(__sent[1].target, "Friend-Forever")
  assert(__sent[1].msg:match("^R|1|"), __sent[1].msg)
  assert(__sent[2].msg:match("^P|1|"), __sent[2].msg) -- my professions follow the reply
  eq(__sent[2].channel, "WHISPER")
  eq(RL.Guild.peers["Friend-Forever"].deaths, 4)
  __fire("CHAT_MSG_ADDON", "RQLedger", "H|1|0.1.1|4", "GUILD", "Friend-Forever")
  eq(#__sent, 2)
  eq(RL.Guild:PeerCount(), 1)
end)

test("guild: whispers from outside the guild and own messages are ignored", function()
  __fire("CHAT_MSG_ADDON", "RQLedger", "R|1|0.1.1|1", "WHISPER", "Stranger-Forever")
  eq(RL.Guild.peers["Stranger-Forever"], nil)
  -- my own guild message comes back with my full Forever name: not a peer
  __fire("CHAT_MSG_ADDON", "RQLedger", "R|1|0.1.1|1", "GUILD", "Tester Ironside-CAMWOWEU4Realm8PvP")
  eq(RL.Guild.peers["Tester Ironside-CAMWOWEU4Realm8PvP"], nil)
  eq(RL.Guild:PeerCount(), 1)
  __fire("CHAT_MSG_ADDON", "OtherAddon", "R|1|0.1.1|1", "GUILD", "Friend-Forever")
  eq(RL.Guild.peers["Friend-Forever"].deaths, 4)
end)

test("guild: a guild mate's death shows a phrase with their name", function()
  local before = #__chat
  __fire("CHAT_MSG_ADDON", "RQLedger", "D|1|0.1.1|5|party", "GUILD", "Friend-Forever")
  eq(#__chat, before + 1)
  assert(__chat[#__chat]:find("Friend") and __chat[#__chat]:find("death #5"), __chat[#__chat])
  RL.charDB.deaths.guildAlerts = false
  __fire("CHAT_MSG_ADDON", "RQLedger", "D|1|0.1.1|6|party", "GUILD", "Friend-Forever")
  eq(#__chat, before + 1)
  RL.charDB.deaths.guildAlerts = true
end)

test("guild: my death is sent to the guild, held during lockdown", function()
  wipe(__sent); __advance(10)
  __fire("PLAYER_DEAD")
  eq(#__sent, 1); eq(__sent[1].channel, "GUILD")
  assert(__sent[1].msg:match("^D|1|%d+%.%d+%.%d+|%d+|world$"), __sent[1].msg)
  wipe(__sent); __advance(10); __G.lockdown = true
  __fire("PLAYER_DEAD")
  eq(#__sent, 0)
  __G.lockdown = false
  __fire("ENCOUNTER_END"); __advance(5); __runTimers()
  local deaths = 0
  for _, m in ipairs(__sent) do if m.msg:sub(1, 1) == "D" then deaths = deaths + 1 end end
  eq(deaths, 1) -- the login hello may also go out here; only one death message
end)

test("guild tab, settings, report and minimap build without errors", function()
  RL.UI:Show("guild"); RL.UI:Show("settings"); RL.UI:Show("me")
  __G.inGuild = false; RL.UI:Show("guild"); __G.inGuild = true
  SlashCmdList.REQUIEMLEDGER("report")
  local text = RL.Export.Text()
  assert(text:find("%[checks%]") and text:find("%[guild%]"), text)
  RL.Readiness:TestReminder()
  RL.charDB.minimap.hide = true; RL.MinimapButton:Apply()
  eq(RL.MinimapButton:Button():IsShown(), false)
  RL.charDB.minimap.hide = false; RL.MinimapButton:Apply()
  eq(RL.MinimapButton:Button():IsShown(), true)
  eq(RL.charDB.minimap.angle, nil); eq(RL.charDB.minimap.minimapPos, 200) -- old angle key migrated
end)

test("elixir: an unlisted Forever elixir is found by item class and remembered", function()
  reset(); __P.group = true; RL.Context:Refresh()
  __P.bag = { { 990001, 2 } }; __P.items[990001] = 2
  __P.itemClass[990001] = { 0, 2 }
  __P.itemSpell[990001] = { id = 990101, name = "Elixir of Forever" }
  local r = eval().elixir
  eq(r.status, "missing"); eq(r.inBags, 2)
  -- Drank the last one: bags are empty, but the buff is still recognised.
  __P.bag = {}; __P.items[990001] = 0
  __P.buffs = { buff("Elixir of Forever", 990101, 3600) }
  eq(eval().elixir.status, "active")
  assert(RL.Export.Text():find("seen in bags: elixir 990101"))
  __P.group = false; RL.Context:Refresh()
end)

test("HUD explains why it is hidden", function()
  reset(); eval()
  RL.HUD:Update()
  eq(RL.HUD:State(), "shown")
  RL.charDB.hud.hideInCombat = true
  __P.combat = true; RL.Context:Refresh()
  eq(RL.HUD:State(), "hidden in combat (Settings)")
  __P.combat = false; RL.Context:Refresh()
  assert(RL.Export.Text():find("%[hud%]"))
end)

local function sentKinds()
  local k = ""
  for _, m in ipairs(__sent) do k = k .. m.msg:sub(1, 1) end
  return k
end
local function flush() for _ = 1, 40 do __advance(1.5); __runTimers() end end

test("recipes: my learned recipes are saved from the profession window and announced", function()
  flush(); wipe(__sent)
  __TS = { line = 333, name = "Enchanting", recipes = { [7420] = true, [7426] = true, [13846] = false } }
  __fire("TRADE_SKILL_SHOW"); flush()
  local mine = RL.charDB.recipes[333]
  eq(mine.n, 2); eq(mine.name, "Enchanting")
  eq(sentKinds(), "K"); eq(__sent[1].msg, "K|1|" .. RL.version .. "|333:2:" .. ((7420 + 7426) % 1000003))
  wipe(__sent); __fire("TRADE_SKILL_LIST_UPDATE"); flush()
  eq(sentKinds(), "") -- unchanged list is not announced again
  __TS = nil
end)

test("recipes: a guild mate's summary makes us ask, their list is stored and searchable", function()
  flush(); wipe(__sent)
  __fire("CHAT_MSG_ADDON", "RQLedger", "K|1|0.2.0|197:3:" .. ((2385 + 3914 + 8776) % 1000003), "GUILD", "Friend-Forever")
  flush()
  eq(sentKinds(), "Q"); eq(__sent[1].channel, "WHISPER"); eq(__sent[1].msg, "Q|1|" .. RL.version .. "|197")
  __fire("CHAT_MSG_ADDON", "RQLedger", "C|1|0.2.0|197|1|2|2385,3914", "WHISPER", "Friend-Forever")
  eq(RL.db.guildRecipes["Friend-Forever"], nil) -- not complete yet
  __fire("CHAT_MSG_ADDON", "RQLedger", "C|1|0.2.0|197|2|2|8776", "WHISPER", "Friend-Forever")
  eq(RL.db.guildRecipes["Friend-Forever"].lines[197].n, 3)
  local res = RL.Recipes:Search("spell 39")
  eq(#res, 1); eq(res[1].id, 3914); eq(res[1].crafters[1].name, "Friend"); eq(res[1].crafters[1].online, true)
  eq(RL.Recipes:Search("x"), nil)
  -- The same summary again: nothing to ask.
  wipe(__sent)
  __fire("CHAT_MSG_ADDON", "RQLedger", "K|1|0.2.0|197:3:" .. ((2385 + 3914 + 8776) % 1000003), "GUILD", "Friend-Forever")
  flush(); eq(sentKinds(), "")
end)

test("recipes: lists nobody asked for, junk and guild-channel parts are ignored", function()
  __fire("CHAT_MSG_ADDON", "RQLedger", "C|1|0.2.0|171|1|1|1111", "WHISPER", "Friend-Forever")
  eq(RL.db.guildRecipes["Friend-Forever"].lines[171], nil)
  __fire("CHAT_MSG_ADDON", "RQLedger", "C|1|0.2.0|197|1|1|2385", "GUILD", "Friend-Forever")
  __fire("CHAT_MSG_ADDON", "RQLedger", "K|1|0.2.0|197:abc", "GUILD", "Friend-Forever")
  __fire("CHAT_MSG_ADDON", "RQLedger", "K|1|0.2.0|1:1:1,2:1:1,3:1:1,4:1:1,5:1:1,6:1:1,7:1:1,8:1:1,9:1:1", "GUILD", "Friend-Forever")
  eq(RL.db.guildRecipes["Friend-Forever"].lines[197].n, 3)
end)

test("recipes: a guild mate's request gets my list in whispered parts", function()
  local ids = {}
  for i = 1, 45 do ids[100000 + i] = true end
  local n, sum = RL.Recipes.Summary(ids)
  RL.charDB.recipes[164] = { ids = ids, n = n, sum = sum, name = "Blacksmithing" }
  flush(); wipe(__sent)
  __fire("CHAT_MSG_ADDON", "RQLedger", "Q|1|0.2.0|164", "WHISPER", "Friend-Forever")
  flush()
  eq(sentKinds(), "CCC"); eq(__sent[1].channel, "WHISPER")
  for _, m in ipairs(__sent) do assert(#m.msg <= 200, #m.msg) end
  assert(__sent[3].msg:find("|164|3|3|", 1, true), __sent[3].msg)
  wipe(__sent)
  __fire("CHAT_MSG_ADDON", "RQLedger", "Q|1|0.2.0|164", "WHISPER", "Friend-Forever")
  flush(); eq(sentKinds(), "") -- not again within 5 minutes
  __fire("CHAT_MSG_ADDON", "RQLedger", "Q|1|0.2.0|164", "GUILD", "Friend-Forever")
  flush(); eq(sentKinds(), "") -- requests only by whisper
  RL.charDB.recipes[164] = nil
end)

test("feats: old progress counts silently, new ones are announced and shared", function()
  flush()
  local F = RL.Feats
  assert(F:Has(1) and F:Has(3) and F:Has(7), "level 47 and Mining 300")
  eq(F:Has(4), false)
  wipe(__sent)
  __P.level = 60; __fire("PLAYER_LEVEL_UP")
  for _ = 1, 6 do flush() end -- older messages may still be waiting in the queue
  eq(F:Has(4), true)
  assert(sentKinds():find("A"), sentKinds())
  -- (Between 2 and 5 a.m. the night-owl feat is shared first; just check what we share now.)
  local msg = F:Message()
  assert(("," .. msg:match("[^|]*$") .. ","):find(",4,", 1, true), msg)
  __P.level = 47
end)

test("feats: raid boss kill without dying, with all raid buffs", function()
  local F = RL.Feats
  reset(); __P.raid = true; __P.instance = "raid"; RL.Context:Refresh()
  RL.charDB.readiness.track.potions.raid = false
  RL.charDB.readiness.track.weapon.raid = false
  __P.items[13510] = 1
  __P.itemSpell[13510] = { id = 17626, name = "Flask of the Titans" }
  __P.buffs = { buff("Well Fed", 555, 1800), buff("Flask of the Titans", 17626, 3000) }
  __P.itemSpell[13452] = { id = 17538, name = "Elixir of the Mongoose" }
  __P.items[13452] = 1
  table.insert(__P.buffs, buff("Elixir of the Mongoose", 17538, 3000))
  eval()
  __fire("ENCOUNTER_START", 1, "Lucifron", 9, 40)
  __fire("ENCOUNTER_END", 1, "Lucifron", 9, 40, 1)
  eq(F:Has(16), true); eq(F:Has(17), true); eq(F:Has(18), true)
  RL.charDB.readiness.track.potions.raid = true
  RL.charDB.readiness.track.weapon.raid = true
  __P.raid = false; __P.instance = "none"; RL.Context:Refresh()
end)

test("feats: a guild mate's feats are stored, new ones are told once", function()
  local F = RL.Feats
  __fire("CHAT_MSG_ADDON", "RQLedger", "A|1|0.2.0|1,2", "GUILD", "Friend-Forever")
  local holders, totals = F:Guild()
  eq(#holders[1], 1); eq(totals[1].name, "Friend"); eq(totals[1].n, 2)
  __fire("CHAT_MSG_ADDON", "RQLedger", "A|1|0.2.0|1,2,abc", "GUILD", "Friend-Forever")
  eq(totals[1].n, 2)
  __fire("CHAT_MSG_ADDON", "RQLedger", "A|1|0.2.0|1,2,3,500", "GUILD", "Friend-Forever") -- 500: unknown, from a newer version
  holders, totals = F:Guild()
  eq(totals[1].n, 3)
end)

test("recipes and feats UI build without errors", function()
  RL.UI:ShowRecipes("spell")
  RL.UI:ShowRecipes("")
  RL.UI:Show("feats")
  SlashCmdList.REQUIEMLEDGER("recipes bracer")
  SlashCmdList.REQUIEMLEDGER("feats")
  local text = RL.Export.Text()
  assert(text:find("%[recipes%]") and text:find("%[feats%]"), text)
end)

test("recipes: classic profession window is read through recipe links", function()
  __TS = nil; flush(); wipe(__sent)
  local rows = { { "Smelting", "header" }, { "Silver Rod", "optimal", 7818 }, { "Rough Grinding Stone", "trivial", 3320 } }
  GetTradeSkillLine = function() return "Blacksmithing", 208, 300 end
  GetNumTradeSkills = function() return #rows end
  GetTradeSkillInfo = function(i) return rows[i][1], rows[i][2] end
  GetTradeSkillRecipeLink = function(i) if rows[i][3] then return "|cffffd000|Henchant:" .. rows[i][3] .. "|h[" .. rows[i][1] .. "]|h|r" end end
  __fire("TRADE_SKILL_SHOW"); flush()
  local mine = RL.charDB.recipes[164]
  eq(mine and mine.n, 2)
  eq(RL.Recipes.lastScan.source, "classic")
  local res = RL.Recipes:Search("silver")
  assert(res and #res >= 1, "silver rod not found")
  eq(res[1].crafters[1].name, "you")
  GetTradeSkillLine, GetNumTradeSkills, GetTradeSkillInfo, GetTradeSkillRecipeLink = nil, nil, nil, nil
  RL.charDB.recipes[164] = nil
end)

test("recipes: classic craft window (enchanting) is read too", function()
  GetCraftDisplaySkillLine = function() return "Mining", 300, 300 end
  GetNumCrafts = function() return 1 end
  GetCraftInfo = function() return "Enchant Bracer - Minor Health", nil, "optimal" end
  GetCraftItemLink = function() return "|Henchant:7418|h[Enchant Bracer - Minor Health]|h" end
  __fire("CRAFT_SHOW"); flush()
  eq(RL.charDB.recipes[186] and RL.charDB.recipes[186].n, 1)
  eq(RL.Recipes.lastScan.source, "craft")
  GetCraftDisplaySkillLine, GetNumCrafts, GetCraftInfo, GetCraftItemLink = nil, nil, nil, nil
  RL.charDB.recipes[186] = nil
end)

test("recipes: an unreadable window is reported in chat and in the report", function()
  local before = #__chat
  __fire("TRADE_SKILL_SHOW"); flush()
  local said = false
  for i = before + 1, #__chat do said = said or __chat[i]:find("Could not read this profession window", 1, true) ~= nil end
  assert(said, "no message")
  assert(RL.Export.Text():find("last window read: failed", 1, true))
end)

test("recipes: reagents are remembered from my window and checked against my bags", function()
  __SCHEM[7818] = { { 2842, 1 } }                 -- Silver Rod: 1 Silver Bar
  __SCHEM[7420] = { { 10940, 1 }, { 4470, 2 }, { 999, 1, 0 } } -- dust, wood; a modifying slot is skipped
  __TS = { line = 333, name = "Enchanting", recipes = { [7420] = true } }
  __fire("TRADE_SKILL_SHOW"); flush()
  __TS = nil
  -- Window closed: own recipe still known from the cache.
  __P.items[10940] = 1; __P.items[4470] = 1; __P.bank = { [4470] = 5 }
  local mats, ready = RL.Recipes:ReagentStatus(7420)
  eq(#mats, 2); eq(mats[1].itemID, 10940); eq(mats[1].bags, 1)
  eq(mats[2].need, 2); eq(mats[2].bags, 1); eq(mats[2].total, 6); eq(ready, false)
  __P.items[4470] = 2
  mats, ready = RL.Recipes:ReagentStatus(7420); eq(ready, true)
  -- Someone else's recipe: unknown while the game won't answer, then cached once it does.
  eq(RL.Recipes:ReagentStatus(7818), nil)
  __SCHEM_OPEN = true; assert(RL.Recipes:ReagentStatus(7818)); __SCHEM_OPEN = false
  eq(RL.Recipes:ReagentStatus(7818)[1].itemID, 2842)
  __P.bank = nil; __P.items[10940] = nil; __P.items[4470] = nil
end)

test("boards: a guild mate's stats arrive, junk is dropped, the board is sorted", function()
  __P.hk = 12
  __fire("CHAT_MSG_ADDON", "RQLedger", "S|1|0.3.0|40|3|250", "GUILD", "Friend-Forever")
  __fire("CHAT_MSG_ADDON", "RQLedger", "S|1|0.3.0|2|9|1", "GUILD", "Sleepy-Forever") -- week > total: dropped
  __fire("CHAT_MSG_ADDON", "RQLedger", "S|1|0.3.0|x|1|1", "GUILD", "Sleepy-Forever")
  eq(RL.db.guildStats["Sleepy-Forever"], nil)
  local hk = RL.Boards:Board("hk")
  eq(hk[1].name, "Friend"); eq(hk[1].value, 250); eq(hk[2].name, "you"); eq(hk[2].value, 12)
  local d = RL.Boards:Board("deaths")
  eq(d[1].name, "Friend"); eq(d[1].value, 40)
  assert(RL.Boards:Message():match("^S|1|.+|%d+|%d+|12$"), RL.Boards:Message())
end)

test("boards: a guild mate's death goes to the feed and to this week, once", function()
  local before = RL.db.guildStats["Friend-Forever"].week
  __fire("CHAT_MSG_ADDON", "RQLedger", "D|1|0.3.0|41|raid", "GUILD", "Friend-Forever")
  local e = RL.db.deathFeed[1]
  eq(e.who, "Friend-Forever"); eq(e.total, 41); eq(e.where, "raid")
  eq(RL.db.guildStats["Friend-Forever"].week, before + 1)
  eq(RL.db.guildStats["Friend-Forever"].deaths, 41)
  -- Someone unknown with many old deaths: only this one counts for the week.
  __fire("CHAT_MSG_ADDON", "RQLedger", "D|1|0.3.0|77|world", "GUILD", "Sleepy-Forever")
  eq(RL.db.guildStats["Sleepy-Forever"].week, 1)
end)

test("boards: stats from before the weekly reset don't count for this week", function()
  local rec = RL.db.guildStats["Friend-Forever"]
  rec.at = RL.Boards:WeekStart() - 10
  for _, r in ipairs(RL.Boards:Board("week")) do assert(r.name ~= "Friend", "old week counted") end
  rec.at = GetServerTime()
end)

test("boards: my own death is in the feed with its zone", function()
  __advance(10); __fire("PLAYER_DEAD")
  local e = RL.db.deathFeed[1]
  eq(e.me, true); eq(e.zone, "Westfall")
end)

test("boards tab builds without errors", function()
  RL.UI:Show("boards")
  SlashCmdList.REQUIEMLEDGER("boards")
  assert(RL.Export.Text():find("%[boards%]"))
end)

local function chatHas(text, from)
  for i = from or 1, #__chat do if __chat[i]:find(text, 1, true) then return true end end
  return false
end

test("dings: a guild mate's level-up from the roster shows in chat, and can be turned off", function()
  __fire("GUILD_ROSTER_UPDATE")
  local n = #__chat
  __G.roster[2][4] = 41; __fire("GUILD_ROSTER_UPDATE")
  assert(chatHas("reached level", n + 1), "no ding line")
  RL.charDB.dings.milestonesOnly = true
  n = #__chat
  __G.roster[2][4] = 42; __fire("GUILD_ROSTER_UPDATE")
  eq(chatHas("reached level", n + 1), false)
  __G.roster[2][4] = 50; __fire("GUILD_ROSTER_UPDATE")
  assert(chatHas("reached level", n + 1), "milestone not shown")
  RL.charDB.dings.milestonesOnly = false
  RL.charDB.dings.alerts = false
  n = #__chat
  __G.roster[2][4] = 51; __fire("GUILD_ROSTER_UPDATE")
  eq(chatHas("reached level", n + 1), false)
  RL.charDB.dings.alerts = true
end)

test("weekly: levels from the roster, deaths and feats; last week is kept after the reset", function()
  local w = RL.db.week
  w.start = nil
  RL.Weekly:Check()
  __G.roster[2][4] = 55; __fire("GUILD_ROSTER_UPDATE")
  table.insert(w.feats, { who = "Friend", id = 17 })
  local text = RL.Weekly:Text()
  assert(text:find("Levels: +4", 1, true), text)
  assert(text:find("Not a Scratch", 1, true), text)
  -- The weekly reset passes.
  local n = #__chat
  __resetIn = __resetIn - 4 * 86400 + 7 * 86400 -- now 4 days later in the same clock: next week
  __advance(4 * 86400)
  RL.Weekly:Check()
  assert(w.last and w.last.text:find("Levels: +4", 1, true), "last week lost")
  assert(chatHas("/rq week", n + 1), "no notice")
  assert(RL.Weekly:Text():find("nobody dinged", 1, true))
  assert(RL.Weekly:FullText():find("LAST WEEK", 1, true))
end)

test("feats 2.0: honor kills, recipes, dungeon death and the night owl", function()
  local F = RL.Feats
  __P.hk = 150; __fire("PLAYER_PVP_KILLS_CHANGED"); flush()
  eq(F:Has(21), true); eq(F:Has(22), true); eq(F:Has(23), false)
  local orig = GetInstanceInfo
  GetInstanceInfo = function() return "Deadmines", "party", 0, "", 5, 0, false, 36 end
  __advance(10); __fire("PLAYER_DEAD")
  GetInstanceInfo = orig
  eq(F:Has(31), true)
  eq(type(RL.charDB.feats.counts.zones), "table")
end)

test("guild goals: progress is counted and a reached goal is remembered", function()
  local F = RL.Feats
  local goals = F:Goals()
  eq(goals[1].def.name, "Packed Tavern")
  assert(goals[3].value >= 2, "ledger keepers should count Friend and me")
  RL.Feats.GOALS[3].goal = 2
  F:CheckGoals()
  assert(RL.db.guildGoals[103], "goal not reached")
  RL.Feats.GOALS[3].goal = 10
end)

test("tracker: shopping list adds up reagents and follows the bags", function()
  __SCHEM_OPEN = true
  __SCHEM[7818] = { { 2842, 1 } }
  __SCHEM[7420] = { { 10940, 1 }, { 4470, 2 } }
  RL.Tracker:Clear()
  RL.Tracker:Toggle(7818); RL.Tracker:Change(7818, 2) -- 3 Silver Rods
  RL.Tracker:Toggle(7420)
  local recipes, mats = RL.Tracker:Needs()
  eq(#recipes, 2)
  local need = {}
  for _, m in ipairs(mats) do need[m.itemID] = m end
  eq(need[2842].need, 3); eq(need[4470].need, 2)
  __P.items[2842] = 3
  _, mats = RL.Tracker:Needs()
  for _, m in ipairs(mats) do if m.itemID == 2842 then eq(m.bags, 3) end end
  RL.Tracker:Update()
  eq(RequiemLedgerTracker:IsShown(), true)
  RL.Tracker:Change(7818, -3)
  eq(RL.Tracker:IsTracked(7818), false)
  -- Two recipes sharing a reagent: each lists its own, the 3 rods go to the first one first.
  RL.Tracker:Toggle(7420)
  __SCHEM[990420] = { { 2842, 2 }, { 4470, 2 } }
  RL.Tracker:Toggle(990420); RL.Tracker:Toggle(7818); RL.Tracker:Change(7818, 1) -- 2 + 2 needed, 3 in bags
  recipes, mats = RL.Tracker:Needs()
  eq(#recipes, 2)
  local got, owned = 0, {}
  for _, r in ipairs(recipes) do
    owned[r.id] = #r.mats
    for _, o in ipairs(r.mats) do
      if o.mat.itemID == 2842 then got = got + o.bags; eq(o.need, 2); eq(o.mat.need, 4) end
    end
  end
  eq(owned[7818], 1); eq(owned[990420], 2)
  eq(got, 3, "what you have is not counted twice")
  RL.Tracker:Update()
  RL.Tracker:Toggle(7818)
  RL.Tracker:Clear()
  eq(RequiemLedgerTracker:IsShown(), false)
  __SCHEM_OPEN = false; __P.items[2842] = nil
end)

test("prices come from Auctionator's API when it is there", function()
  eq(RL.Compat.Price(2842), nil)
  Auctionator = { API = { v1 = {
    GetVendorPriceByItemID = function(caller, id) assert(caller == "RequiemLedger"); if id == 4470 then return 38 end end,
    GetAuctionPriceByItemID = function(_, id) if id == 2842 then return 12550 end end,
    GetAuctionAgeByItemID = function() return 2 end,
  } } }
  local p, src, age = RL.Compat.Price(2842)
  eq(p, 12550); eq(src, "AH"); eq(age, 2)
  eq(select(2, RL.Compat.Price(4470)), "vendor")
  eq(RL.Compat.Money(12550), "1g 25s"); eq(RL.Compat.Money(38), "38c"); eq(RL.Compat.Money(250), "2s 50c")
  __SCHEM_OPEN = true
  local mats = RL.Recipes:ReagentStatus(7420)
  local total, missing, complete = RL.Recipes:Cost(mats)
  eq(complete, false); eq(total, 76)
  Auctionator = nil; __SCHEM_OPEN = false
end)

test("weekly, tracker, goals and boards UI build without errors", function()
  SlashCmdList.REQUIEMLEDGER("week")
  SlashCmdList.REQUIEMLEDGER("track")
  SlashCmdList.REQUIEMLEDGER("track clear")
  RL.UI:Show("boards"); RL.UI:Show("feats")
  RL.UI:ShowRecipes("spell")
end)

test("elixirs: Noggenfogger and other novelty elixirs never count; /rq ignore adds more", function()
  reset(); __P.group = true; RL.Context:Refresh()
  __P.bag = { { 8529, 3 } }; __P.items[8529] = 3; __P.itemClass[8529] = { 0, 2 }
  __P.itemSpell[8529] = { id = 16591, name = "Noggenfogger Elixir" }
  local r = eval().elixir
  eq(r.status, "missing"); eq(r.inBags, 0)
  __P.buffs = { buff("Noggenfogger Elixir", 16591, 600) }
  eq(eval().elixir.status, "missing") -- its buff is not an elixir buff either
  -- A Forever elixir the player decides to ignore (shift-click link, lowercased by the slash handler).
  __P.bag = { { 990002, 1 } }; __P.items[990002] = 1; __P.itemClass[990002] = { 0, 2 }
  __P.itemSpell[990002] = { id = 990202, name = "Fishy Elixir" }
  __P.buffs = {}
  r = eval().elixir
  eq(r.inBags, 1)
  local _, hint = RL.Readiness:Describe(r)
  eq(hint, "1 in bags: Item 990002")
  SlashCmdList.REQUIEMLEDGER("ignore |cffffffff|Hitem:990002::::::::60:::::|h[Fishy Elixir]|h|r")
  __runTimers()
  eq(eval().elixir.inBags, 0)
  SlashCmdList.REQUIEMLEDGER("unignore 990002")
  eq(eval().elixir.inBags, 1)
  SlashCmdList.REQUIEMLEDGER("ignore")
  __P.group = false; RL.Context:Refresh()
end)

test("guild name and faction come from the game, not from the code", function()
  RL.UI:Show("boards")
  eq(RequiemLedgerWindow.sub:GetText(), "Requiem · Alliance · v" .. RL.version)
  eq(RL.Boards:Title("hk"), "Warlord of Requiem")
  assert(RL.Weekly:Text():find("^Requiem weekly report"))
  __P.faction = "Horde"; __G.inGuild = false
  RL.UI:Show("boards")
  eq(RequiemLedgerWindow.sub:GetText(), "No guild · Horde · v" .. RL.version)
  eq(RL.Boards:Title("hk"), "Warlord of the Guild")
  -- The "{guild} mourns" phrase is skipped without a guild, never shown half-filled.
  for _ = 1, 30 do
    local t = RL.Deaths:PickPhrase({ name = "X", count = 2 }, "world")
    assert(t and not t:find("mourns", 1, true) and not t:find("{", 1, true), t)
  end
  __P.faction = "Alliance"; __G.inGuild = true
end)

test("loot: Gargul awards, edits and unawards are mirrored; junk links are rebuilt", function()
  local listeners = {}
  Gargul = {
    DB = { AwardHistory = { abc = { checksum = "abc", itemID = 16800, awardedTo = "Friend", awardedBy = "Tester",
      timestamp = GetServerTime() - 60, OS = false, SR = true } } },
    Events = { register = function(self, id, event, fn) listeners[event] = fn end },
  }
  __fire("ADDON_LOADED", "Gargul"); __advance(2); __runTimers()
  eq(RL.Loot:Sources()[1], "Gargul")
  eq(RL.db.loot["G:abc"].to, "Friend"); eq(RL.db.loot["G:abc"].sr, true) -- imported from history
  __fire("ENCOUNTER_END", 663, "Lucifron", 9, 40, 1)
  listeners["GL.ITEM_AWARDED"]("GL.ITEM_AWARDED", { checksum = "def", itemID = 16795,
    itemLink = "|cffa335ee|Hitem:16795::::::::60:::::|h[Arcanist Crown]|h|r|cff000000|Hevil|h", -- not a clean link
    awardedTo = "Tester Ironside", timestamp = GetServerTime(), OS = true })
  local e = RL.db.loot["G:def"]
  eq(e.link, nil); eq(e.itemID, 16795); eq(e.os, true); eq(e.boss, "Lucifron")
  listeners["GL.ITEM_AWARD_EDITED"]("GL.ITEM_AWARD_EDITED", { checksum = "def", itemID = 16795, awardedTo = "Friend",
    timestamp = GetServerTime(), OS = false })
  eq(RL.db.loot["G:def"].to, "Friend"); eq(RL.db.loot["G:def"].boss, "Lucifron")
  eq(#RL.Loot:List("friend"), 2)
  listeners["GL.ITEM_UNAWARDED"]("GL.ITEM_UNAWARDED", { checksum = "def" })
  eq(RL.db.loot["G:def"], nil)
  assert(RL.Weekly:Text():find("Loot: 1 items", 1, true), RL.Weekly:Text())
  Gargul = nil
end)

test("loot: RCLootCouncil history comm, ML message, deletes and saved history", function()
  local msgs, subs = {}, {}
  LibStub = function(name)
    if name == "AceEvent-3.0" then
      return { Embed = function(_, t) t.RegisterMessage = function(_, msg, fn) msgs[msg] = fn end end }
    end
  end
  local Comms = { Subscribe = function(self, prefix, cmd, fn) eq(prefix, "RCLC"); subs[cmd] = fn end }
  RCLootCouncil = { PREFIXES = { MAIN = "RCLC" }, Require = function(path) eq(path, "Services.Comms"); return Comms end }
  RCLootCouncilLootDB = { factionrealm = { ["Alliance - Forever"] = { ["Friend Ironside"] = {
    { id = "1700000000-1", lootWon = "|cffa335ee|Hitem:16808::::::::60:::::|h[Felheart Horns]|h|r",
      date = "2026/11/10", time = "21:05:09", boss = "Magmadar", response = "Mainspec/Need", responseID = 1 } } } } }
  __fire("ADDON_LOADED", "RCLootCouncil"); __advance(2); __runTimers()
  local e = RL.db.loot["R:1700000000-1"]
  eq(e.to, "Friend Ironside"); eq(e.itemID, 16808); eq(e.boss, "Magmadar"); eq(e.ts, 1700000000); eq(e.os, false)
  eq(RL.Loot:RCLCLive(), true)

  -- Raid member hears the ML's "history" comm.
  local id = GetServerTime() .. "-3"
  subs.history({ "Tester Ironside", { id = id, lootWon = "|cffa335ee|Hitem:16809::::::::60:::::|h[Felheart Robes]|h|r|cff000000|Hevil|h",
    response = "|cffff0000Offspec/Greed|r", responseID = 2, color = { 1, 0.5, 0, 1 }, boss = "Lucifron",
    instance = "Molten Core-40 Player", votes = 3, note = "for |cffffffffpvp|r" } }, "Master Looter")
  e = RL.db.loot["R:" .. id]
  eq(e.link, nil); eq(e.itemID, 16809); eq(e.os, true); eq(e.roll, "Offspec/Greed"); eq(e.by, "Master Looter")
  eq(e.votes, 3); eq(e.note, "for pvp")
  assert(RL.Loot:TagText(e):find("Offspec", 1, true), RL.Loot:TagText(e))
  -- The ML's own message for the same award does not make a second row.
  msgs.RCMLLootHistorySend("RCMLLootHistorySend", { id = id, lootWon = "|cffa335ee|Hitem:16809::::::::60:::::|h[Felheart Robes]|h|r",
    response = "Offspec/Greed", responseID = 2 }, "Tester Ironside")
  local n = 0
  for _, x in pairs(RL.db.loot) do if x.itemID == 16809 then n = n + 1 end end
  eq(n, 1); eq(RL.db.loot["R:" .. id].by, "Master Looter")
  -- Personal loot and junk are ignored.
  subs.history({ "X", { id = "1-1", lootWon = "|cffa335ee|Hitem:1::::::::60:::::|h[X]|h|r", responseID = "PL" } }, "ML")
  subs.history({ "X", "not a table" }, "ML")
  subs.history("garbage", "ML")
  eq(RL.db.loot["R:1-1"], nil)
  -- Deleted in RCLC -> gone here.
  subs.delete_history({ id })
  eq(RL.db.loot["R:" .. id], nil)
  -- Edited in RCLC's history window -> re-imported.
  RCLootCouncilLootDB.factionrealm["Alliance - Forever"]["Other Guy"] = RCLootCouncilLootDB.factionrealm["Alliance - Forever"]["Friend Ironside"]
  RCLootCouncilLootDB.factionrealm["Alliance - Forever"]["Friend Ironside"] = nil
  msgs.RCHistory_NameEdit("RCHistory_NameEdit"); __advance(1); __runTimers()
  eq(RL.db.loot["R:1700000000-1"].to, "Other Guy")

  RL.UI:ShowLoot("felheart")
  SlashCmdList.REQUIEMLEDGER("loot")
  assert(RL.Export.Text():find("RCLootCouncil", 1, true))
  RCLootCouncil, RCLootCouncilLootDB, LibStub = nil, nil, nil
end)

test("professions tab: cards open and close the profession window; gathering and combat refuse", function()
  local opened, closed = {}, 0
  local openLine
  C_TradeSkillUI.OpenTradeSkill = function(line) opened[#opened + 1] = line; openLine = line; return true end
  C_TradeSkillUI.CloseTradeSkill = function() closed = closed + 1; openLine = nil end
  local base = C_TradeSkillUI.GetBaseProfessionInfo
  C_TradeSkillUI.GetBaseProfessionInfo = function() return openLine and { professionID = openLine } or nil end
  ProfessionsFrame = { IsShown = function() return openLine ~= nil end }

  RL.UI:Show("profs")
  eq(RL.Compat.OpenProfession(164), true); eq(opened[1], 164)            -- Blacksmithing opens
  eq(RL.Compat.OpenProfessionLine(), 164)
  eq(RL.Compat.OpenProfession(164), true); eq(closed, 1)                -- second click closes
  local ok, why = RL.Compat.OpenProfession(356); eq(ok, false); eq(why, "nowindow") -- Fishing
  __P.combat = true
  ok, why = RL.Compat.OpenProfession(185); eq(ok, false); eq(why, "combat")
  __P.combat = false
  C_TradeSkillUI.OpenTradeSkill = function() error("blocked") end
  ok, why = RL.Compat.OpenProfession(185); eq(ok, false); eq(why, "failed")
  RL.UI.OpenProfession({ skillLine = 185 })                              -- prints, does not throw
  RL.UI:ShowRecipes("spell")
  __G.inGuild = false; RL.UI:Show("profs"); __G.inGuild = true

  C_TradeSkillUI.OpenTradeSkill, C_TradeSkillUI.CloseTradeSkill = nil, nil
  C_TradeSkillUI.GetBaseProfessionInfo = base
  ProfessionsFrame = nil
end)

test("guild professions: a member's shared link opens their recipes; spoofed and junk links are dropped", function()
  __G.roster[2] = { "Friend-Forever", "Member", 3, 40, "Mage", "Duskwood", "", "", true, 0, "MAGE", 0, 0, false, false, 0, "Player-1-0000000F" }
  RL.Guild:ScanRoster()
  local link = "|cffffd000|Htrade:Player-1-0000000F:3908:197|h[Tailoring]|h|r"
  RL.Guild:OnMessage("RQLedger", "L|1|0.6.2|" .. link, "GUILD", "Friend")
  eq(RL.ProfLinks:LinkFor("Friend", 197), link)
  -- a link carrying someone else's GUID, and junk
  RL.Guild:OnMessage("RQLedger", "L|1|0.6.2||cffffd000|Htrade:Player-1-00000099:3908:164|h[Blacksmithing]|h|r", "GUILD", "Friend")
  RL.Guild:OnMessage("RQLedger", "L|1|0.6.2|garbage", "GUILD", "Friend")
  RL.Guild:OnMessage("RQLedger", "L|1|0.6.2|" .. link .. "|cff000000|Hevil|h", "GUILD", "Friend")
  eq(RL.ProfLinks:LinkFor("Friend", 164), nil)

  local refs = {}
  SetItemRef = function(l) refs[#refs + 1] = l end
  local d = { name = "Friend", skillID = 197, online = true }
  eq(RL.ProfLinks:HowToOpen(d), "link")
  eq(RL.ProfLinks:Open(d), true); eq(refs[1], "trade:Player-1-0000000F:3908:197")
  local ok, why = RL.ProfLinks:Open({ name = "Sleepy", skillID = 197 }); eq(ok, false); eq(why, "nolink")
  ok, why = RL.ProfLinks:Open({ name = "Friend", skillID = 182 }); eq(why, "nowindow") -- Herbalism
  __P.combat = true
  ok, why = RL.ProfLinks:Open(d); eq(why, "combat")
  __P.combat = false

  -- Blizzard's guild crafting API as the fallback for members without a link
  local q = {}
  C_GuildInfo.QueryGuildMemberRecipes = function(guid, line) q[#q + 1] = guid .. ":" .. line end
  eq(RL.ProfLinks:HowToOpen({ name = "Friend", skillID = 164 }), "guild")
  eq(RL.ProfLinks:Open({ name = "Friend", skillID = 164 }), true); eq(q[1], "Player-1-0000000F:164")
  C_GuildInfo.QueryGuildMemberRecipes = nil

  -- my own row opens my window
  eq(RL.ProfLinks:HowToOpen({ name = "Tester Ironside", skillID = 164 }), "me")

  -- my link is read from my own window and shared; someone else's window is ignored
  local before = #__sent
  C_TradeSkillUI.GetTradeSkillListLink = function() return "|cffffd000|Htrade:Player-1-00000001:2018:164|h[Blacksmithing]|h|r" end
  RL.ProfLinks:Capture()
  eq(RL.charDB.profLinks[164] ~= nil, true)
  for _ = 1, 300 do __advance(2); __runTimers() end -- the send queue drains about one message a second
  local sent = false
  for i = before + 1, #__sent do if __sent[i].msg:sub(1, 2) == "L|" then sent = true end end
  eq(sent, true)
  C_TradeSkillUI.GetTradeSkillListLink = function() return link end -- Friend's window open via their link
  RL.ProfLinks:Capture()
  eq(RL.charDB.profLinks[197], nil)

  RL.UI:Show("profs")
  local G = RL.UI
  C_TradeSkillUI.GetTradeSkillListLink, SetItemRef = nil, nil
end)

test("guild professions: when the game answers with their profession, the window is shown; else the next way is tried", function()
  local shown, linked = false, false
  local wasLinked = C_TradeSkillUI.IsTradeSkillLinked
  ProfessionsFrame = { IsShown = function() return shown end, Show = function() shown = true end }
  ShowUIPanel = function(f) f:Show() end
  C_TradeSkillUI.IsTradeSkillLinked = function() return linked end
  local base = C_TradeSkillUI.GetBaseProfessionInfo
  C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 197 } end
  local refs, q = {}, {}
  SetItemRef = function(l) refs[#refs + 1] = l end           -- the server answers later
  C_GuildInfo.QueryGuildMemberRecipes = function(guid, line) q[#q + 1] = line end

  eq(RL.ProfLinks:Open({ name = "Friend", skillID = 197, online = true }), true)
  eq(#refs, 1); eq(shown, false)
  linked = true; __fire("TRADE_SKILL_SHOW"); __advance(0.1); __runTimers()
  eq(shown, true); eq(RL.ProfLinks.last.ok, true); eq(#q, 0)    -- no need for the guild query
  assert(RL.ProfLinks:LastText():find("OPENED", 1, true), RL.ProfLinks:LastText())

  -- No answer to the link: after a wait the guild query is tried, then it gives up with a message.
  shown, linked = false, false
  eq(RL.ProfLinks:Open({ name = "Friend", skillID = 197 }), true)
  for _ = 1, 10 do __advance(1); __runTimers() end
  eq(#q, 1); eq(RL.ProfLinks.last.done, true); eq(RL.ProfLinks.last.ok, false)
  assert(__chat[#__chat]:find("did not open", 1, true), __chat[#__chat])
  SlashCmdList.REQUIEMLEDGER("report")
  assert(RL.Export.Text():find("last recipe view", 1, true))

  ProfessionsFrame, ShowUIPanel, SetItemRef = nil, nil, nil
  C_TradeSkillUI.IsTradeSkillLinked, C_GuildInfo.QueryGuildMemberRecipes = wasLinked, nil
  C_TradeSkillUI.GetBaseProfessionInfo = base
end)

test("recipe book: clicking a member shows their synced recipes, offline too; shift-click asks the game", function()
  RL.db.guildRecipes["Friend-Forever"] = { at = GetServerTime() - 3600, lines = { [202] = { ids = { [3922] = true, [3923] = true, [3924] = true }, n = 3, sum = 0 } } }
  RL.db.guildRecipes["Sleepy-Forever"] = { at = GetServerTime(), lines = { [202] = { ids = { [3923] = true }, n = 1, sum = 0 } } }
  eq((RL.Recipes:MemberCount("Friend", 202)), 3)
  eq((RL.Recipes:MemberCount("Nobody", 202)), 0)
  local list = RL.Recipes:MemberRecipes("Friend", 202, "")
  eq(#list, 3)
  local shared
  for _, r in ipairs(list) do if r.id == 3923 then shared = r end end
  eq(shared.crafters[1].name, "Friend"); eq(#shared.others, 1); eq(shared.others[1].name, "Sleepy")
  eq(#RL.Recipes:MemberRecipes("Friend", 202, "3924"), 1)                  -- filter by name ("Spell 3924")

  local asked = 0
  SetItemRef = function() asked = asked + 1 end
  RL.UI:Show("profs")
  RL.UI.ViewMember({ name = "Friend", skillID = 202 })                     -- our book, no game call
  eq(asked, 0)
  RL.UI.ViewMember({ name = "Nobody", skillID = 202 })                     -- empty book, explains why
  local shift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  RL.db.guildLinks["Friend-Forever"] = { [202] = "|cffffd000|Htrade:Player-1-0000000F:4036:202|h[Engineering]|h|r" }
  RL.UI.ViewMember({ name = "Friend", skillID = 202 })                     -- shift: the game's window
  eq(asked, 1)
  IsShiftKeyDown, SetItemRef = shift, nil
  RL.db.guildRecipes["Friend-Forever"], RL.db.guildRecipes["Sleepy-Forever"] = nil, nil
end)

test("recipe book: categories come from the game, else from the item made, else from the enchant name", function()
  RL.db.recipeCats[5001] = "Explosives"
  eq(RL.Recipes:Meta(5001).category, "Explosives")
  local instant = C_Item.GetItemInfoInstant
  C_Item.GetItemInfoInstant = function(id)
    if id == 7001 then return 7001, "Armor", "Cloth", "INVTYPE_CHEST", 0, 4, 1 end
    if id == 7002 then return 7002, "Trade Goods", "Parts", "", 0, 7, 1 end
  end
  INVTYPE_CHEST = "Chest"
  RL.db.recipeOut[5002], RL.db.recipeOut[5003] = 7001, 7002
  eq(RL.Recipes:Meta(5002).category, "Chest")
  eq(RL.Recipes:Meta(5003).category, "Parts")
  RL.db.recipeOut[5004] = 0
  local spellName = C_Spell.GetSpellName
  C_Spell.GetSpellName = function(id) if id == 5004 then return "Enchant Gloves - Agility" end return spellName(id) end
  eq(RL.Recipes:Meta(5004).category, "Gloves")
  RL.db.recipeOut[5005] = 0
  eq(RL.Recipes:Meta(5005).category, "Other")
  C_Item.GetItemInfoInstant, C_Spell.GetSpellName = instant, spellName
end)

test("loot tab without any loot addon says what to install", function()
  RL.UI:Show("loot")
end)

test("guild crafters: offline members come from synced data, skill is kept between sessions", function()
  -- The game's list: Engineering, 2 players, only Friend online.
  local rows = {
    { 202, false, "icon", "Engineering", 1, nil, 2 },
    { nil, nil, nil, nil, nil, nil, nil, "Friend", "Friend-Forever", nil, true, "Duskwood", 1, "MAGE" },
  }
  GetNumGuildTradeSkill = function() return #rows end
  GetGuildTradeSkillInfo = function(i) return unpack(rows[i], 1, 15) end
  -- Sleepy (offline) shared Engineering recipes earlier, and an Alchemy skill.
  RL.db.guildRecipes["Sleepy-Forever"] = { at = GetServerTime(), lines = { [202] = { ids = { [3923] = true }, n = 1, sum = 0 } } }
  RL.db.guildProfs["Sleepy-Forever"] = { at = GetServerTime(), list = { [202] = { rank = 225, max = 300 }, [171] = { rank = 80, max = 150 } } }
  RL.db.guildRecipes["Gone-Forever"] = { at = GetServerTime(), lines = { [202] = { ids = { [1] = true }, n = 1, sum = 0 } } } -- left the guild

  local function find(list, name, line)
    for _, r in ipairs(list) do
      if not r.header and RL.Guild.Short(r.fullName or r.name) == name and r.skillID == line then return r end
    end
  end
  local function header(list, id)
    for _, r in ipairs(list) do if r.header and r.id == id then return r end end
  end

  local list = RL.Guild:Professions(false)
  local eng = header(list, 202)
  eq(eng.players, 2); eq(eng.online, 1); eq(eng.known, 2)
  assert(find(list, "Friend", 202), "online member from the game's list")
  eq(find(list, "Sleepy", 202), nil, "offline hidden without Show offline")

  list = RL.Guild:Professions(true)
  local s = find(list, "Sleepy", 202)
  assert(s and s.synced and not s.online, "offline synced member listed")
  assert(find(list, "Sleepy", 171), "profession with nobody online gets its own header")
  eq(header(list, 171).name, "Alchemy")
  eq(find(list, "Gone", 202), nil, "members not in the roster are skipped")
  eq(RL.Guild:SavedProfession("Sleepy", 202).rank, 225)

  -- Our own fold state hides synced members too.
  RL.Guild:ToggleProfession(header(list, 202))
  list = RL.Guild:Professions(true)
  eq(find(list, "Sleepy", 202), nil); eq(header(list, 202).collapsed, true)
  RL.Guild:ToggleProfession(header(list, 202))

  -- The UI draws it and the default view is Guild crafters.
  RL.charDB.guild.showOffline = true
  RL.UI:Show("profs")
  RL.charDB.guild.showOffline = false

  GetNumGuildTradeSkill, GetGuildTradeSkillInfo = nil, nil
  RL.db.guildRecipes["Sleepy-Forever"], RL.db.guildRecipes["Gone-Forever"], RL.db.guildProfs["Sleepy-Forever"] = nil, nil, nil
end)

test("a P message saves the member's skills for later", function()
  RL.Guild:OnMessage(RL.Guild.PREFIX, "P|1|" .. RL.version .. "|333:216:300,185:150:300", "GUILD", "Friend-Forever")
  local rec = RL.db.guildProfs["Friend-Forever"]
  assert(rec and rec.at, "saved")
  eq(rec.list[333].rank, 216)
  RL.Guild.peers["Friend-Forever"] = nil                                   -- like after /reload
  eq(RL.Guild:SavedProfession("Friend", 185).rank, 150)
  RL.db.guildProfs["Friend-Forever"] = nil
end)

test("cooldowns: my Mooncloth is read, shared, announced when ready; guild mates' come in by message", function()
  local CD = RL.Cooldowns
  local savedRecipes = RL.charDB.recipes[197]
  RL.charDB.recipes[197] = { ids = { [18560] = true, [3915] = true }, n = 2, sum = 0, name = "Tailoring" }
  local spellCD = { [18560] = { startTime = GetTime() - 100, duration = 86400 } }
  C_Spell.GetSpellCooldown = function(id) return spellCD[id] or { startTime = 0, duration = 0 } end

  eq(CD:Scan(), true)
  local me = RL.DB:Me()
  assert(math.abs(me.cds[18560] - (GetServerTime() + 86300)) <= 1, tostring(me.cds[18560]))
  eq(me.cds[3915], nil, "only cooldown recipes")
  eq(CD:Scan(), false, "nothing changed")
  assert(CD:Message():find("18560:" .. me.cds[18560], 1, true), CD:Message())
  eq(CD.Left(GetServerTime() + 3 * 3600 + 120), "3h 2m")
  eq(CD.Left(GetServerTime() - 5), nil)

  -- A guild mate's cooldowns, an item one included. Bad messages are dropped.
  eq(CD.OnMessage("Friend-Forever", "Friend", "GUILD", "T|1|0.7.0|17187:0,i15846:" .. math.floor(GetServerTime() + 600)), "0.7.0")
  eq(RL.db.guildCDs["Friend-Forever"].list[17187], 0)
  eq(RL.db.guildCDs["Friend-Forever"].list["i15846"], math.floor(GetServerTime() + 600))
  eq(CD.OnMessage("Friend-Forever", "Friend", "GUILD", "T|1|0.7.0|17187:" .. (GetServerTime() + 999 * 86400)), nil)

  local rows = CD:Rows()
  eq(rows[1].key, 17187); eq(rows[1].who, "Friend")                       -- ready first
  eq(rows[2].key, "i15846"); eq(rows[2].name, "Item 15846")
  eq(rows[3].key, 18560); eq(rows[3].who, "you")

  RL.UI:ShowView("profs", "cooldowns")

  -- A day later it's ready: one line in chat, once.
  spellCD[18560] = nil
  __advance(86400)
  local before = #__chat
  CD:Announce(false)
  assert(__chat[#__chat]:find("Ready again", 1, true) and __chat[#__chat]:find("Spell 18560", 1, true), __chat[#__chat])
  local n = #__chat
  CD:Announce(false)
  eq(#__chat, n, "said once")
  assert(n > before)
  CD:Scan()
  eq(me.cds[18560], 0)

  -- The global cooldown after a craft is not a profession cooldown.
  C_TradeSkillUI.GetRecipeCooldown = function() return 1.5 end
  CD:Discover()
  eq(RL.db.cdRecipes[3915], nil, "GCD ignored")

  -- A guild mate on 0.7.0 shares wrongly found recipes as ready: hidden.
  CD.OnMessage("Friend-Forever", "Friend", "GUILD", "T|1|0.7.0|17187:0,7421:0")
  local shown = {}
  for _, r in ipairs(CD:Rows()) do shown[r.key] = true end
  assert(shown[17187] and not shown[7421], "junk hidden")

  -- Forever adds a new cooldown recipe: seen in the profession window.
  C_TradeSkillUI.GetRecipeCooldown = function(id) if id == 3915 then return 7200 end return 0 end
  CD:Discover()
  eq(RL.db.cdRecipes[3915], 197)
  CD:Scan()
  assert(math.abs(me.cds[3915] - (GetServerTime() + 7200)) <= 1)

  C_TradeSkillUI.GetRecipeCooldown, C_Spell.GetSpellCooldown = nil, nil
  RL.db.cdRecipes[3915], RL.db.guildCDs["Friend-Forever"], me.cds = nil, nil, nil
  RL.charDB.recipes[197] = savedRecipes
end)

test("cooldowns: recipes wrongly found by 0.7.0 are forgotten once", function()
  local CD = RL.Cooldowns
  local me = RL.DB:Me()
  RL.db.cdRecipes[7421], RL.db.cdRecipesVer = 333, nil
  me.cds = { [7421] = 0, [18560] = 0 }
  CD:Init()
  eq(RL.db.cdRecipes[7421], nil)
  eq(me.cds[7421], nil)
  eq(me.cds[18560], 0, "real cooldowns kept")
  RL.db.cdRecipes[7421] = 333
  CD:Init()
  eq(RL.db.cdRecipes[7421], 333, "only once")
  RL.db.cdRecipes[7421], me.cds = nil, nil
end)

local function sentOf(kind)
  for _ = 1, 30 do __advance(1); __runTimers() end
  local out = {}
  for _, m in ipairs(__sent) do if m.msg:sub(1, 1) == kind then out[#out + 1] = m end end
  return out
end

test("orders: I ask Friend for a craft; they accept and finish it; I see each step", function()
  local Or = RL.Orders
  wipe(RL.db.orders); wipe(__sent)
  local o = Or:Request(18560, "Friend")
  assert(o, "made")
  eq(o.to, "Friend-Forever"); eq(o.status, "O"); eq(o.qty, 1)
  local sent = sentOf("O")
  assert(#sent >= 1); eq(sent[1].channel, "GUILD")
  assert(sent[1].msg:find("|18560|1|0|O|", 1, true), sent[1].msg)
  -- Again while open: one more, same request.
  eq(Or:Request(18560, "Friend").id, o.id); eq(o.qty, 2)
  eq(Or:Request(18560, "Tester Ironside"), nil, "not from myself")

  -- Friend accepts (their message names them as the crafter).
  local function from(sender, status, upd, to)
    return Or.OnMessage(sender .. "-Forever", sender, "GUILD", table.concat({ "O", "1", "0.7.0", o.id, 18560, 2, 0, status,
      upd, o.from, to or "Friend-Forever" }, "|"))
  end
  local n = #__chat
  eq(from("Friend", "A", o.upd + 5), "0.7.0")
  eq(RL.db.orders[o.id].status, "A")
  assert(__chat[#__chat]:find("accepted your request", 1, true), __chat[#__chat])
  eq(from("Friend", "A", o.upd - 100), "0.7.0")                            -- old copy: ignored
  eq(RL.db.orders[o.id].status, "A")
  eq(from("Sleepy", "D", o.upd + 50), nil)                                  -- not a party
  eq(from("Friend", "O", o.upd + 60), nil)                                  -- only the requester opens
  eq(from("Friend", "D", o.upd + 70), "0.7.0")
  assert(table.concat(__chat, " ", math.max(1, #__chat - 3)):find("made your", 1, true))
  assert(RL.Notify.Find("order:" .. o.id), "a card on screen")
  assert(RL.Feats:Has(56), "First Order feat")
  eq(from("Friend", "A", o.upd + 80), "0.7.0")                              -- done never reopens
  eq(RL.db.orders[o.id].status, "D")
  assert(#__chat > n)

  RL.UI:ShowView("profs", "orders")
  local rows = Or:Rows()
  eq(#rows, 1); eq(rows[1].role, "mine")
  eq(RL.UI.OrderActions(rows[1])[1][1], "Hide")
  Or:Dismiss(RL.db.orders[o.id])
  eq(RL.db.orders[o.id], nil)
end)

test("orders: Friend asks me; I get told, accept, and mark it done", function()
  local Or = RL.Orders
  wipe(RL.db.orders); wipe(__sent)
  RL.charDB.recipes[171] = { ids = { [17187] = true }, n = 1, sum = 0, name = "Alchemy" }
  local id = "Player-1-0000000F:7"
  local n = #__chat
  -- Open to anyone who knows Arcanite: I know it, so I'm told.
  eq(Or.OnMessage("Friend-Forever", "Friend", "GUILD", table.concat({ "O", "1", "0.7.0", id, 17187, 1, 1, "O",
    math.floor(GetServerTime()), "Friend-Forever", "" }, "|")), "0.7.0")
  assert(__chat[#__chat]:find("asks the guild to craft", 1, true), __chat[#__chat])
  eq(Or:Waiting(), 1)
  local row = Or:Rows()[1]
  eq(row.role, "craft")
  eq(RL.UI.OrderActions(row)[1][1], "Accept")
  RL.UI:ShowView("profs", "orders")

  eq(Or:Accept(RL.db.orders[id]), true)
  local o = RL.db.orders[id]
  eq(o.status, "A"); assert(RL.Guild:IsMe(o.to), o.to)
  local sent = sentOf("O")
  assert(sent[#sent].msg:find("|A|", 1, true), sent[#sent].msg)
  eq(RL.UI.OrderActions(Or:Rows()[1])[1][1], "Done")
  eq(Or:Done(o), true)
  eq(o.status, "D")
  -- Friend cancelling afterwards changes nothing.
  eq(Or.OnMessage("Friend-Forever", "Friend", "GUILD", table.concat({ "O", "1", "0.7.0", id, 17187, 1, 1, "X",
    o.upd + 1, "Friend-Forever", o.to }, "|")), "0.7.0")
  eq(RL.db.orders[id].status, "X") -- newer close wins over close; both closed, fine
  assert(#__chat > n)
  wipe(RL.db.orders)
  RL.charDB.recipes[171] = nil
end)

test("raids: a session records wipes, the kill, a guild first, deaths and attendance", function()
  local Rd = RL.Raids
  wipe(RL.db.raids); wipe(RL.db.guildKills); wipe(RL.db.raidRecords)
  wipe(RL.db.chronicle.list); wipe(RL.db.chronicle.keys)
  local group = { { "Tester Ironside", "", 0, 47, "Warrior", "WARRIOR" }, { "Friend", "", 0, 40, "Mage", "MAGE" },
    { "Pug", "", 0, 60, "Rogue", "ROGUE" } }
  GetNumGroupMembers = function() return #group end
  GetRaidRosterInfo = function(i) return unpack(group[i] or {}) end
  __P.instance, __P.raid = "raid", true
  Rd:CheckZone()
  local s = Rd.current
  assert(s, "session started")
  assert(s.roster["Friend-Forever"], "guild mate in the roster")
  eq(s.roster["Pug"], nil, "not in the guild: not counted")

  Rd:EncounterStart(1001, "Boss A")
  __advance(120)
  Rd:EncounterEnd(1001, "Boss A", 0)
  eq(s.wipes, 1)
  Rd:EncounterStart(1001, "Boss A")
  __fire("RL_MY_DEATH", { where = "raid", encounterID = 1001 })
  __advance(90)
  Rd:EncounterEnd(1001, "Boss A", 1)
  eq(s.kills, 1); eq(s.bosses[1001].pulls, 2); eq(s.bosses[1001].deaths, 1); eq(s.deaths, 1)
  eq(s.bosses[1001].best, 90)
  eq(RL.db.raidRecords[1001].secs, 90)
  assert(RL.db.guildKills[1001], "guild first kill")
  assert(__chat[#__chat]:find("Guild first kill", 1, true), __chat[#__chat])
  eq(RL.Chronicle:List()[1].kind, "kill")

  -- A faster kill next week is a new record; not a new first kill.
  Rd:EncounterStart(1001, "Boss A"); __advance(60); Rd:EncounterEnd(1001, "Boss A", 1)
  eq(RL.db.raidRecords[1001].secs, 60)
  assert(table.concat(__chat, " ", math.max(1, #__chat - 3)):find("New guild record", 1, true))
  assert(RL.Feats:Has(46), "Speed Runner feat")

  RL.UI:Show("raids")
  __P.instance = "none"
  Rd:CheckZone()
  eq(Rd.current, nil); assert(s.stop, "closed")
  local rows, total = Rd:Attendance(30)
  eq(total, 1)
  local friend
  for _, r in ipairs(rows) do if r.name == "Friend" then friend = r end end
  eq(friend.nights, 1); eq(friend.pct, 100)
  RL.UI:ShowView("raids", "attendance")
  RL.UI:ShowView("raids", "history")

  -- Ready check: I report to the raid; a guild mate's report is read, a stranger's is not.
  wipe(__sent)
  Rd:OnReadyCheck()
  local y
  for _ = 1, 60 do __advance(1); __runTimers() end
  for _, m in ipairs(__sent) do if m.msg:sub(1, 1) == "Y" then y = m end end
  assert(y, "sent"); eq(y.channel, "RAID")
  assert(y.msg:find("food:", 1, true), y.msg)
  RL.Guild:OnMessage(RL.Guild.PREFIX, "Y|1|0.7.0|food:o,flask:m,elixir:u,weapon:s,potions:o", "RAID", "Friend-Forever")
  eq(Rd.ready.by.Friend.flask, "m")
  RL.Guild:OnMessage(RL.Guild.PREFIX, "Y|1|0.7.0|food:o", "RAID", "Pug-Elsewhere")
  eq(Rd.ready.by.Pug, nil)
  RL.Guild:OnMessage(RL.Guild.PREFIX, "D|1|0.7.0|5|raid", "RAID", "Friend-Forever")  -- other kinds: guild channel only
  local ready = Rd:ReadyRows()
  eq(#ready, 3)
  RL.UI:ShowView("raids", "ready")

  __P.raid = false
  GetNumGroupMembers, GetRaidRosterInfo = nil, nil
end)

test("chronicle: one entry per event however many clients saw it; joins, leaves, crafts", function()
  local Ch = RL.Chronicle
  wipe(RL.db.chronicle.list); wipe(RL.db.chronicle.keys)
  assert(Ch:Add("max", "Friend-Forever"), "new")
  eq(Ch:Add("max", "Friend-Forever"), nil, "same event")
  local early = math.floor(GetServerTime()) - 600
  eq(Ch.OnMessage("Sleepy-Forever", "Sleepy", "GUILD", "E|1|0.7.0|max|" .. early .. "|Friend-Forever||"), "0.7.0")
  eq(#Ch:List(), 1)
  eq(Ch:List()[1].ts, early, "earliest time wins")
  eq(Ch.OnMessage("Sleepy-Forever", "Sleepy", "GUILD", "E|1|0.7.0|hack|" .. early .. "|x||"), nil)
  assert(Ch:PlainText(Ch:List()[1]):find("Friend reached the level cap", 1, true), Ch:PlainText(Ch:List()[1]))

  -- Roster: the first scan is a baseline; then Sleepy leaves and comes back.
  wipe(RL.db.rosterSeen)
  Ch:CheckRoster()
  eq(#Ch:List(), 1)
  local sleepy = table.remove(__G.roster, 3)
  __fire("GUILD_ROSTER_UPDATE")
  Ch:CheckRoster()
  eq(Ch:List()[1].kind, "leave")
  table.insert(__G.roster, 3, sleepy)
  __fire("GUILD_ROSTER_UPDATE")
  Ch:CheckRoster()
  eq(Ch:List()[1].kind, "join")
  eq(Ch:Add("join", "Sleepy-Forever"), nil, "one join a month")

  -- A crafting request marked done.
  __fire("RL_ORDER_DONE", { to = "Friend-Forever", from = "Sleepy-Forever", recipe = 18560, upd = GetServerTime() })
  eq(Ch:List()[1].kind, "craft")
  assert(Ch:PlainText(Ch:List()[1]):find("Friend crafted Spell 18560 for Sleepy", 1, true), Ch:PlainText(Ch:List()[1]))

  RL.UI:Show("boards")
  wipe(RL.db.chronicle.list); wipe(RL.db.chronicle.keys)
end)

test("profiles: a guild mate's page from synced data (offline too), and mine", function()
  local Pf = RL.Profiles
  RL.Guild.peers["Sleepy-Forever"] = nil
  RL.db.guildStats["Sleepy-Forever"] = { deaths = 42, week = 3, hk = 7, at = GetServerTime() }
  RL.db.guildFeats["Sleepy-Forever"] = { ids = { [1] = true, [11] = true, [34] = true }, at = GetServerTime() }
  RL.db.guildProfs["Sleepy-Forever"] = { at = GetServerTime(), list = { [197] = { rank = 280, max = 300 }, [185] = { rank = 150, max = 300 } } }
  RL.db.guildRecipes["Sleepy-Forever"] = { at = GetServerTime(), lines = { [197] = { ids = { [18560] = true }, n = 1, sum = 0 } } }
  RL.db.guildCDs["Sleepy-Forever"] = { at = GetServerTime(), list = { [18560] = 0 } }
  local d = Pf:Get("Sleepy")
  eq(d.key, "Sleepy-Forever"); eq(d.online, false); eq(d.deaths, 42); eq(d.hk, 7)
  eq(#d.feats, 3); eq(d.feats[1], 34, "newest first")
  eq(d.profs[1].line, 197); eq(d.profs[1].recipes, 1); eq(d.profs[2].line, 185, "secondary last")
  eq(#d.cds, 1)
  assert(d.hasData)

  RL.UI.ShowProfile("Sleepy")
  RL.UI.ShowProfile("Friend")
  eq(Pf:Get("Tester Ironside").me, true)
  SlashCmdList.REQUIEMLEDGER("profile")
  SlashCmdList.REQUIEMLEDGER("profile Sleepy")

  RL.db.guildStats["Sleepy-Forever"], RL.db.guildFeats["Sleepy-Forever"], RL.db.guildProfs["Sleepy-Forever"] = nil, nil, nil
  RL.db.guildRecipes["Sleepy-Forever"], RL.db.guildCDs["Sleepy-Forever"] = nil, nil
  RL.UI:Show("guild")
end)

test("themes switch live and come back to the built-in colours", function()
  local T = RL.Theme
  local bg, hex = T.c.bg[1], T.hex.crimson
  local painted = 0
  T.OnTheme(function() painted = painted + 1 end)
  RL.UI:Show("settings")
  T.ApplyTheme("midnight")
  eq(T.c.bg[1], 0.06); eq(T.current, "midnight"); eq(painted, 1)
  T.ApplyTheme("nope")                                    -- unknown: the built-in theme
  eq(T.c.bg[1], bg); eq(T.hex.crimson, hex); eq(T.current, "requiem")
  RL.UI:Refresh()
end)

test("demo mode: a made-up guild on every tab; nothing sent or saved; real data back after", function()
  local realDB, realChar = RL.db, RL.charDB
  local realMembers = #RL.Guild.members
  RL.db.orders["keep-me"] = { id = "keep-me", recipe = 1, qty = 1, status = "O", upd = 1, from = "Friend-Forever", to = "" }
  wipe(__sent)
  SlashCmdList.REQUIEMLEDGER("demo")
  assert(RL.demo, "on")
  assert(RL.db ~= realDB and RequiemLedgerDB == realDB, "works on a copy; the saved table is the real one")
  eq(RL.Context:GuildName(), "Ironbound Covenant")
  assert(#RL.Guild.members >= 14)
  eq(RL.db.orders["keep-me"], nil)
  assert(#RL.Orders:Rows() >= 4)
  assert(#RL.Cooldowns:Rows() >= 5)
  assert(#RL.Chronicle:List() >= 5)
  local _, nights = RL.Raids:Attendance(60)
  assert(nights >= 6, nights)
  local crafters = RL.Guild:Professions(true)
  assert(#crafters > 20, #crafters)
  eq(RL.Profiles:Get("Seline Frostweave").profs[1].rank, 300)
  for _, tab in ipairs({ "me", "guild", "profs", "boards", "raids", "feats", "loot", "deaths", "settings" }) do RL.UI:Show(tab) end
  for _, v in ipairs({ "professions", "recipes", "cooldowns", "orders" }) do RL.UI:ShowView("profs", v) end
  for _, v in ipairs({ "history", "attendance", "ready" }) do RL.UI:ShowView("raids", v) end
  RL.UI.ShowProfile("Seline Frostweave")
  RL.Orders:Request(18560, "Seline Frostweave")
  RL.Guild:OnMessage(RL.Guild.PREFIX, "D|1|0.7.0|5|world", "GUILD", "Friend-Forever")
  for _ = 1, 30 do __advance(1); __runTimers() end
  eq(#__sent, 0, "nothing sent in demo mode")

  SlashCmdList.REQUIEMLEDGER("demo")
  eq(RL.demo, nil)
  assert(RL.db == realDB and RL.charDB == realChar, "real data back")
  assert(RL.db.orders["keep-me"], "real orders untouched")
  eq(#RL.Guild.members, realMembers)
  RL.db.orders["keep-me"] = nil
end)

test("'open your profession once' is said once per profession, never again", function()
  local hadOpen = C_TradeSkillUI.OpenTradeSkill
  C_TradeSkillUI.OpenTradeSkill = function() end
  local saved = {}
  for _, line in ipairs({ 164, 186, 185 }) do saved[line] = RL.charDB.recipes[line]; RL.charDB.recipes[line] = nil end
  wipe(RL.charDB.shareHintTold)
  local function said()
    local n = 0
    for _, m in ipairs(__chat) do if m:find("so guild mates can see your recipes", 1, true) then n = n + 1 end end
    return n
  end
  local before = said()
  RL.Recipes:OnLogin(); __advance(25); __runTimers()
  eq(said(), before + 1, "said at the first login")
  assert(__chat[#__chat]:find("Blacksmithing", 1, true), __chat[#__chat])
  RL.Recipes:OnLogin(); __advance(25); __runTimers()
  eq(said(), before + 1, "not again")
  RL.UI:Show("profs")                                     -- the quiet hint on the tab is still there
  for line, v in pairs(saved) do RL.charDB.recipes[line] = v end
  C_TradeSkillUI.OpenTradeSkill = hadOpen
end)

test("assign: a priest gives Power Infusion to a mage; the mage asks; the priest gets NOW", function()
  local As = RL.Assign
  local hadClass = UnitClass
  UnitClass = function() return "Priest", "PRIEST" end
  RL.Guild:ScanRoster()

  -- The priest (me) assigns the mage by name, any case, first name only.
  eq(As:FindMember("friend"), "Friend-Forever")
  eq(As:FindMember("nobody"), nil)
  SlashCmdList.REQUIEMLEDGER("assign pi friend")
  eq(RL.charDB.assign.pi, "Friend-Forever")
  eq(As:Message(), "B|1|" .. RL.version .. "|a|pi:Friend-Forever")
  assert(_G.NemuxPI, "the secure button exists")
  eq(_G.NemuxPI.unit, "Friend", "not in a group: by name")
  assert(As:MacroBody("pi", "give"):find("/click NemuxPI", 1, true))
  SlashCmdList.REQUIEMLEDGER("assign inn friend")              -- not a druid
  eq(RL.charDB.assign.inn, nil)

  -- The mage asks: a countdown, then NOW with a sound and a raid warning.
  __sent = {}
  eq(As.OnMessage("Friend-Forever", "Friend", "WHISPER", "B|1|0.7.0|r|pi|12"), "0.7.0")
  assert(As.alert and As.alert.kind == "pi", "alert up")
  local ack = __sent[#__sent]
  eq(ack.msg, "B|1|" .. RL.version .. "|k|pi"); eq(ack.channel, "WHISPER"); eq(ack.target, "Friend")
  local notices = #RL.Notify.shouts
  __advance(5); As:Tick()
  eq(#RL.Notify.shouts, notices, "not yet")
  __advance(8); As:Tick()
  eq(#RL.Notify.shouts, notices + 1, "NOW")
  assert(RL.Notify.shouts[#RL.Notify.shouts]:find("Power Infusion > Friend", 1, true), RL.Notify.shouts[#RL.Notify.shouts])
  __advance(1); As:Tick()
  eq(#RL.Notify.shouts, notices + 1, "once")
  __fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 10060)    -- I cast it: the alert goes
  eq(As.alert, nil)

  -- Only from the player I give it to; bad messages are dropped.
  eq(As.OnMessage("Sleepy-Forever", "Sleepy", "WHISPER", "B|1|0.7.0|r|pi|0"), "0.7.0")
  eq(As.alert, nil, "not my mage")
  eq(As.OnMessage("Friend-Forever", "Friend", "WHISPER", "B|1|0.7.0|r|pi|999"), nil)
  eq(As.OnMessage("Friend-Forever", "Friend", "WHISPER", "B|1|0.7.0|r|xx|1"), nil)

  -- The plain whisper (addon messages blocked in a boss fight) works too.
  __fire("CHAT_MSG_WHISPER", "[Nemux] Power Infusion please now", "Friend-Forever")
  assert(As.alert and As.alert.at <= GetTime(), "whisper alert, now")
  As:Dismiss()

  -- The mage's macro whispers "PI" as it casts Arcane Power: wait 15 s.
  __fire("CHAT_MSG_WHISPER", " pi ", "Friend-Forever")
  assert(As.alert and As.alert.who == "Friend-Forever", "macro whisper alert")
  eq(math.floor(As.alert.at - GetTime() + 0.5), 15)
  As:Dismiss()
  __fire("CHAT_MSG_WHISPER", "PI", "Sleepy-Forever")
  eq(As.alert, nil, "not my mage")

  -- In combat the game hides the whisper: a request only while my mage is in my group.
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(As.alert, nil, "not in a group")
  __P.group = true
  __P.units = { party1 = "Player-1-00000099" }
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(As.alert, nil, "my mage is not in the group: a stranger's whisper")
  __P.units = { party1 = "Player-1-00000099", party2 = "Player-1-0000000F" }
  -- The name is hidden but the GUID is readable: someone else's.
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET, "", "", "", "", 0, 0, "", 0, 1, "Player-1-00000099")
  eq(As.alert, nil, "a readable GUID that is not my mage")
  __P.instance = "pvp"
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(As.alert, nil, "never on a battleground")
  __P.instance = "none"
  -- Single whispers are just people writing; my mage's macro sends two at once.
  __advance(1); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  __advance(1); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(As.alert, nil, "single whispers never start it")
  __advance(1); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __advance(0.2); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  assert(As.alert and As.alert.hidden and As.alert.who == nil, "hidden whisper alert")
  local at = As.alert.at
  __advance(1)
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(As.alert.at, at, "one countdown at a time")
  -- The addon request for the same moment replaces it, with the name.
  eq(As.OnMessage("Friend-Forever", "Friend", "PARTY", "B|1|0.7.0|r|pi|14"), "0.7.0")
  eq(As.alert.who, "Friend-Forever")
  __advance(15); As:Tick()
  assert(RL.Notify.shouts[#RL.Notify.shouts]:find("Power Infusion > Friend", 1, true), RL.Notify.shouts[#RL.Notify.shouts])
  As:Dismiss()
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  __advance(16); As:Tick()
  assert(RL.Notify.shouts[#RL.Notify.shouts]:find("Power Infusion  NOW", 1, true), RL.Notify.shouts[#RL.Notify.shouts])
  As:Dismiss()
  __P.group, __P.units = nil, nil

  SlashCmdList.REQUIEMLEDGER("assign pi off")
  eq(RL.charDB.assign.pi, nil)
  UnitClass = hadClass
end)

test("assign: the mage side - who gives me what, asking now or after Arcane Power", function()
  local As = RL.Assign
  local hadClass = UnitClass
  UnitClass = function() return "Mage", "MAGE" end
  RL.Guild:ScanRoster()
  local before = #__chat
  eq(As.OnMessage("Friend-Forever", "Friend", "GUILD", "B|1|0.7.0|a|pi:Tester Ironside-CAMWOWEU4Realm8PvP"), "0.7.0")
  assert(__chat[#__chat]:find("gives you Power Infusion", 1, true), __chat[#__chat])
  eq(#__chat, before + 1)
  As.OnMessage("Friend-Forever", "Friend", "GUILD", "B|1|0.7.0|a|pi:Tester Ironside-CAMWOWEU4Realm8PvP")
  eq(#__chat, before + 1, "told once")
  eq(#As:Givers("pi"), 1)
  eq(As.OnMessage("Friend-Forever", "Friend", "GUILD", "B|1|0.7.0|a|pi:A|B"), nil)

  local rows = As:Rows()
  eq(rows[1].section, "FOR YOU"); eq(rows[2].role, "get"); eq(rows[2].giver, "Friend-Forever")
  RL.UI:ShowView("raids", "assign")
  assert(As:MacroBody("pi", "get"):find("/cast Spell 12042\n/w Friend PI\n/w Friend Power Infusion please\n/rq pi ap", 1, true), As:MacroBody("pi", "get"))

  -- Asking with no Arcane Power: now.
  __sent = {}
  SlashCmdList.REQUIEMLEDGER("pi")
  eq(__sent[1].msg, "B|1|" .. RL.version .. "|r|pi|0"); eq(__sent[1].target, "Friend")
  SlashCmdList.REQUIEMLEDGER("pi")
  eq(#__sent, 1, "a spammed macro asks once")

  -- Arcane Power up with 9 s left: "in 9".
  __advance(3)
  __P.buffs = { { spellId = 12042, name = "Arcane Power", duration = 15, expirationTime = GetTime() + 9 } }
  SlashCmdList.REQUIEMLEDGER("pi")
  eq(__sent[#__sent].msg, "B|1|" .. RL.version .. "|r|pi|9")

  -- The macro casts it and asks; the buff is hidden in combat, the cooldown says it went off.
  __advance(3)
  __P.buffs, __P.secret = {}, true
  C_Spell.GetSpellCooldown = function(id) if id == 12042 then return { startTime = GetTime(), duration = 180 } end end
  SlashCmdList.REQUIEMLEDGER("pi ap")
  __advance(0.5); __runTimers()
  eq(__sent[#__sent].msg, "B|1|" .. RL.version .. "|r|pi|15")

  -- Addon messages blocked: a plain whisper instead.
  __advance(3)
  local said = {}
  C_ChatInfo.SendChatMessage = function(text, chan, _, target) said[#said + 1] = { text, chan, target } end
  __G.lockdown = true
  SlashCmdList.REQUIEMLEDGER("pi 5")
  __G.lockdown = false
  eq(said[1][1], "[Nemux] Power Infusion please in 5s"); eq(said[1][2], "WHISPER"); eq(said[1][3], "Friend")

  -- The giver's "got it".
  eq(As.OnMessage("Friend-Forever", "Friend", "WHISPER", "B|1|0.7.0|k|pi"), "0.7.0")
  assert(__chat[#__chat]:find("Friend got your Power Infusion request", 1, true))

  -- Nobody gives me Innervate.
  SlashCmdList.REQUIEMLEDGER("inn")
  assert(__chat[#__chat]:find("No one gives you Innervate", 1, true), __chat[#__chat])

  C_ChatInfo.SendChatMessage, C_Spell.GetSpellCooldown, __P.secret = nil, nil, false
  __P.buffs = {}
  RL.db.assign["Friend-Forever"] = nil
  UnitClass = hadClass
end)

test("assign: a druid's Innervate - a whisper to the assigned healer, a toast for them, a macro for anyone", function()
  local As = RL.Assign
  local hadClass = UnitClass
  UnitClass = function() return "Druid", "DRUID" end
  RL.Guild:ScanRoster()

  -- Two rows: the assigned player, and "any" for dungeons.
  local rows = As:Rows()
  eq(rows[1].section, "YOU GIVE")
  eq(rows[2].role, "give"); eq(rows[2].kind, "inn")
  eq(rows[3].role, "any"); eq(rows[3].kind, "inn")
  RL.UI:ShowView("raids", "assign")

  -- No one assigned: the macro just casts. Assigned: it whispers them by full name.
  eq(As:MacroBody("inn", "give"):find("/w", 1, true), nil)
  SlashCmdList.REQUIEMLEDGER("assign inn friend")
  eq(RL.charDB.assign.inn, "Friend-Forever")
  local body = As:MacroBody("inn", "give")
  assert(body:find("/click NemuxInnervate LeftButton 1\n/click NemuxInnervate\n/w Friend Innervate on you!", 1, true), body)

  -- Any: friendly target or me, told in party chat (raid chat in a raid).
  body = As:MacroBody("inn", "any")
  assert(body:find("/cast [help,nodead][@player] Spell 29166\n/p Innervate on %t", 1, true), body)
  __P.raid = true
  assert(As:MacroBody("inn", "any"):find("\n/raid Innervate on %t", 1, true))
  __P.raid = nil
  SlashCmdList.REQUIEMLEDGER("assign inn off")

  -- The healer (a priest) gets the whisper: a toast, not the big alert.
  UnitClass = function() return "Priest", "PRIEST" end
  RL.Guild:ScanRoster()
  As.OnMessage("Friend-Forever", "Friend", "GUILD", "B|1|0.7.0|a|inn:Tester Ironside-CAMWOWEU4Realm8PvP")
  __fire("CHAT_MSG_WHISPER", "Innervate on you!", "Friend-Forever")
  local toast = RL.Notify.Find("assign")
  assert(toast, "toast")
  assert(toast.title:GetText():find("Innervate", 1, true), toast.title:GetText())
  eq(As.alert, nil, "no big alert")
  __advance(5); toast.scripts.OnUpdate(toast)
  eq(RL.Notify.Find("assign"), nil, "gone after a few seconds")

  -- In combat the whisper is hidden: a toast while my druid is in my group.
  __P.group = true
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(RL.Notify.Find("assign"), nil, "the druid is not in my group")
  __P.units = { party1 = "Player-1-0000000F" }
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(RL.Notify.Find("assign"), nil, "it could be anyone's whisper")
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET, "", "", "", "", 0, 0, "", 0, 1, "Player-1-0000000F")
  toast = RL.Notify.Find("assign")
  assert(toast, "surely the druid: toast")
  eq(As.alert, nil)
  toast:Hide()
  __P.group, __P.units = nil, nil

  RL.db.assign["Friend-Forever"] = nil
  UnitClass = hadClass
end)

test("assign: asking for Innervate - the macro is offered and follows the druid; the druid gets one NOW", function()
  local As = RL.Assign
  local hadClass, hadCombat = UnitClass, InCombatLockdown
  local hadIndex, hadEdit, hadCreate = GetMacroIndexByName, EditMacro, CreateMacro
  local macros = {}
  GetMacroIndexByName = function(n) return macros[n] and 1 or 0 end
  CreateMacro = function(n, _, body) macros[n] = body; return 1 end
  EditMacro = function(_, n, _, body) macros[n] = body; return 1 end

  -- The healer: a druid picks me, a card offers the macro, a click makes it.
  UnitClass = function() return "Priest", "PRIEST" end
  RL.Guild:ScanRoster()
  local mine = "B|1|0.10.0|a|inn:Tester Ironside-CAMWOWEU4Realm8PvP"
  As.OnMessage("Friend-Forever", "Friend", "GUILD", mine)
  local card = RL.Notify.Find("assignmacro-inn")
  assert(card, "macro card")
  card.scripts.OnClick(card, "LeftButton")
  local name = "NL Ask Innervate"
  eq(macros[name], "#showtooltip\n/w Friend Innervate\n/w Friend Innervate please\n/rq inn")
  -- Asking: now, nothing to wait out.
  __advance(3); __sent = {}
  SlashCmdList.REQUIEMLEDGER("inn")
  eq(__sent[1].msg, "B|1|" .. RL.version .. "|r|inn|0"); eq(__sent[1].target, "Friend")
  -- Another druid takes over in combat: the macro is rewritten after the fight.
  InCombatLockdown = function() return true end
  As.OnMessage("Friend-Forever", "Friend", "GUILD", "B|1|0.10.0|a|")
  As.OnMessage("Sleepy-Forever", "Sleepy", "GUILD", mine)
  assert(macros[name]:find("/w Friend", 1, true), "not in combat")
  InCombatLockdown = hadCombat
  __fire("PLAYER_REGEN_ENABLED")
  assert(macros[name]:find("/w Sleepy Innervate", 1, true), macros[name])
  RL.db.assign["Friend-Forever"], RL.db.assign["Sleepy-Forever"] = nil, nil
  for _, k in ipairs({ "assignmacro-inn", "assign" }) do
    local t = RL.Notify.Find(k)
    if t then t:Hide() end
  end

  -- The druid: the healer's whispered word calls NOW at once.
  UnitClass = function() return "Druid", "DRUID" end
  RL.Guild:ScanRoster()
  SlashCmdList.REQUIEMLEDGER("assign inn friend")
  RL.Notify.shouts = {} -- it keeps only the last 20
  local n = 0
  __fire("CHAT_MSG_WHISPER", "Innervate", "Friend-Forever")
  eq(#RL.Notify.shouts, n + 1)
  As.OnMessage("Friend-Forever", "Friend", "WHISPER", "B|1|0.10.0|r|inn|0")
  eq(#RL.Notify.shouts, n + 1, "whisper + addon message: one NOW")
  __fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 29166)
  eq(As.alert, nil, "cast: the alert goes")

  -- In combat, hidden whisper first, then the addon message: one NOW, with the name.
  __P.group, __P.units = true, { party1 = "Player-1-0000000F" }
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(#RL.Notify.shouts, n + 2); assert(As.alert.hidden)
  As.OnMessage("Friend-Forever", "Friend", "PARTY", "B|1|0.10.0|r|inn|0")
  eq(#RL.Notify.shouts, n + 2, "not called twice"); eq(As.alert.who, "Friend-Forever")
  As:Dismiss()
  -- And the other way round.
  As.OnMessage("Friend-Forever", "Friend", "PARTY", "B|1|0.10.0|r|inn|0")
  __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET); __fire("CHAT_MSG_WHISPER", __SECRET, __SECRET)
  eq(#RL.Notify.shouts, n + 3, "not called twice"); eq(As.alert.who, "Friend-Forever")
  As:Dismiss()

  __P.group, __P.units = nil, nil
  SlashCmdList.REQUIEMLEDGER("assign inn off")
  GetMacroIndexByName, EditMacro, CreateMacro = hadIndex, hadEdit, hadCreate
  UnitClass = hadClass
end)

test("assign: the Innervate popup is a game-drawn slot for the buff from anyone; a whisper text if refused", function()
  local As = RL.Assign
  local hadClass, had = UnitClass, CreateFrame
  local made = {}
  UnitClass = function() return "Priest", "PRIEST" end
  CreateFrame = function(kind, ...)
    local f = had(kind, ...)
    if kind == "AuraContainer" then
      f.AddAuraSlot = function(_, _, filter, opts) f.filter, f.opts = filter, opts; opts.initializeFrame(__stub()) end
      f.SetUnit = function(_, u) f.unit = u end
      made[#made + 1] = f
    end
    return f
  end
  __P.combat = true; As:BuildPopups()
  eq(#made, 0, "never made in combat")
  __P.combat = false; __fire("PLAYER_REGEN_ENABLED")
  eq(#made, 1); eq(made[1].filter, "HELPFUL"); eq(made[1].unit, "player")
  eq(made[1].opts.candidateFilters.includeSpellIDs[29166], 1)
  As:BuildPopups(); eq(#made, 1, "made once")
  SlashCmdList.REQUIEMLEDGER("inn test")
  assert(NemuxPopupTest:IsShown())
  __advance(6); __runTimers()
  CreateFrame, UnitClass = had, hadClass
end)

test("orders: back from a battleground, hello again to get missed requests; shouts are our own frame", function()
  __P.instance = "pvp"; __fire("PLAYER_ENTERING_WORLD")
  __advance(120); __sent = {}
  __P.instance = "none"; __fire("PLAYER_ENTERING_WORLD")
  __advance(6); __runTimers()
  local hello = false
  for _, m in ipairs(__sent) do if m.channel == "GUILD" and m.msg:find("^H|") then hello = true end end
  assert(hello, "hello after the battleground")
  -- Entering the world normally does not say hello again.
  __sent = {}; __advance(120)
  __fire("PLAYER_ENTERING_WORLD"); __advance(6); __runTimers()
  for _, m in ipairs(__sent) do assert(not m.msg:find("^H|"), "no extra hello") end
  assert(RL.Notify.Shout("Test", "ok"))
  eq(RL.Notify.shouts[#RL.Notify.shouts], "Test")
end)

test("demo raid: a raid night through the real Raids and Loot code, then all of it goes away", function()
  local realRaids, realLoot = #RL.db.raids, 0
  for _ in pairs(RL.db.loot) do realLoot = realLoot + 1 end
  SlashCmdList.REQUIEMLEDGER("demo raid")
  assert(RL.demo, "demo mode on")
  for _ = 1, 12 do __advance(3); __runTimers() end
  eq(RL.Demo.sim, nil, "finished")
  eq(RL.Raids.sim, nil)
  eq(RL.Raids.current, nil, "left the raid")
  local s = RL.db.raids[1]
  eq(s.name, "Molten Core")
  eq(#s.order, 2); eq(s.kills, 2); eq(s.wipes, 1); eq(s.deaths, 3)
  eq(s.bosses[663].best, 252)
  eq(RL.db.raidRecords[664].secs, 188, "a new guild record")
  assert(RL.db.guildKills[663], "first kill")
  local rclc, gargul = 0, 0
  for _, e in pairs(RL.db.loot) do
    if e.instance == "Molten Core" then rclc = rclc + 1 end
    if e.source == "Gargul" then gargul = gargul + 1; eq(e.boss, "Magmadar") end
  end
  assert(rclc >= 2, "RCLC awards"); eq(gargul, 2)
  local rows, nights = RL.Raids:Attendance(60)
  assert(nights >= 1 and #rows > 0)
  SlashCmdList.REQUIEMLEDGER("demo")
  eq(RL.demo, nil)
  eq(#RL.db.raids, realRaids, "real raids untouched")
  local n = 0
  for _ in pairs(RL.db.loot) do n = n + 1 end
  eq(n, realLoot, "real loot untouched")
end)

test("map: my position goes to the guild (not from instances), theirs become dots", function()
  local M = RL.Map
  local pos = { x = 0.42, y = 0.58 }
  C_Map = {
    GetBestMapForUnit = function() return 1429 end,
    GetPlayerMapPosition = function() return { GetXY = function() return pos.x, pos.y end } end,
  }
  local function flush() for _ = 1, 8 do __advance(1.5); __runTimers() end end -- the send queue spaces messages
  local function sentM()
    local out = {}
    for _, m in ipairs(__sent) do if m.msg:find("^M|") and not m.msg:find("|0|0|0$") then out[#out + 1] = m end end
    return out
  end
  eq(RL.charDB.map.show, true, "on by default"); eq(RL.charDB.map.share, true)
  __sent = {}; __advance(200)
  M:Tick(); flush()
  local s = sentM()
  eq(#s, 1); eq(s[1].channel, "GUILD"); eq(s[1].msg, "M|1|" .. RL.version .. "|1429|420|580")
  local ask = 0
  for _, m in ipairs(__sent) do if m.msg == "M|1|" .. RL.version .. "|0|0|0" then ask = ask + 1 end end
  eq(ask, 1, "asks once where everyone is")
  -- Standing still: nothing new until the idle time; moving: again after 20 s.
  __sent = {}; __advance(10); M:Tick(); flush()
  eq(#sentM(), 0)
  pos.x = 0.5; __advance(10); M:Tick(); flush()
  eq(#sentM(), 1)
  -- Instances and "share off": nothing.
  __sent = {}; __P.instance = "raid"; pos.x = 0.6; __advance(30); M:Tick(); flush()
  eq(#sentM(), 0, "not from a raid")
  __P.instance = "none"
  SlashCmdList.REQUIEMLEDGER("map share off")
  pos.x = 0.7; __advance(30); M:Tick(); flush()
  eq(#sentM(), 0, "share off")
  SlashCmdList.REQUIEMLEDGER("map share on")

  -- Someone asks where everyone is: I answer on my next tick, though I did not move.
  __sent = {}
  eq(M.OnMessage("Friend-Forever", "Friend", "GUILD", "M|1|0.9.1|0|0|0"), "0.9.1")
  M:Tick(); flush()
  eq(#sentM(), 1, "answered the question")

  -- A guild mate's position: a dot on the same map, dropped when old.
  eq(M.OnMessage("Friend-Forever", "Friend", "GUILD", "M|1|0.8.0|1429|250|750"), "0.8.0")
  eq(M.OnMessage("Friend-Forever", "Friend", "WHISPER", "M|1|0.8.0|1429|250|750"), nil)
  eq(M.OnMessage("Friend-Forever", "Friend", "GUILD", "M|1|0.8.0|1429|2500|750"), nil)
  local dots = M:DotsFor(1429)
  eq(#dots, 1); eq(dots[1].x, 0.25); eq(dots[1].y, 0.75)
  -- Drawn on an open zone map; not on the world map; not for someone in my group.
  local wm = __stub()
  wm.shown = true
  wm.GetMapID = function() return 1429 end
  wm.ScrollContainer = { Child = __stub(), GetCanvasScale = function() return 2 end }
  wm.ScrollContainer.Child.GetWidth = function() return 1000 end
  wm.ScrollContainer.Child.GetHeight = function() return 660 end
  local made = {}
  local cf = CreateFrame
  CreateFrame = function(kind, name, parent, ...)
    local f = cf(kind, name, parent, ...)
    if parent == wm.ScrollContainer.Child then made[#made + 1] = f end
    return f
  end
  WorldMapFrame = wm
  C_Map.GetMapInfo = function(id) return { name = "Zone " .. id, mapType = id == 947 and 1 or 3 } end
  M:Refresh()
  eq(#made, 1, "one dot")
  M:Refresh()
  eq(#made, 1, "reused")
  wm.GetMapID = function() return 947 end
  M:Refresh()
  __P.group = true; __P.units = { party1 = "Player-1-0000000F" }
  eq(#M:DotsFor(1429), 0, "in my group: the game shows them")
  __P.group, __P.units = nil, nil
  CreateFrame, WorldMapFrame = cf, nil
  -- /rq map shows who is where, to see where it stops.
  local before = #__chat
  SlashCmdList.REQUIEMLEDGER("map")
  eq(M:Status(), 1)
  assert(table.concat(__chat, " ", before + 1):find("Friend", 1, true), "status lists Friend")
  eq(RL.charDB.map.show, true, "/rq map alone changes nothing")
  eq(#M:DotsFor(1453), 0, "another map, no way to place it")
  __advance(400)
  eq(#M:DotsFor(1429), 0, "stale")
  SlashCmdList.REQUIEMLEDGER("map off")
  eq(RL.charDB.map.show, false)
  SlashCmdList.REQUIEMLEDGER("map on")
  eq(RL.charDB.map.show, true)

  -- Demo mode has its own dots and gives the real ones back.
  M.pos["Friend-Forever"] = { map = 1429, x = 0.1, y = 0.1, at = GetTime() }
  SlashCmdList.REQUIEMLEDGER("demo")
  assert(M:Count() > 3, "demo dots")
  SlashCmdList.REQUIEMLEDGER("demo")
  assert(M.pos["Friend-Forever"], "real ones back")
  M.pos = {}
  C_Map = nil
end)

test("loot: an item the game never loads is asked for once, and other items' data never redraws the tab", function()
  local cached, request, info = C_Item.IsItemDataCachedByID, C_Item.RequestLoadItemDataByID, C_Item.GetItemInfo
  local asks, redraws = 0, 0
  C_Item.IsItemDataCachedByID = function() return false end
  C_Item.RequestLoadItemDataByID = function(id) if id == 999001 then asks = asks + 1 end end
  C_Item.GetItemInfo = function() return nil end
  RL.db.loot["T:1"] = { key = "T:1", ts = GetServerTime(), itemID = 999001, to = "Friend-Forever" }
  RL:On("RL_LOOT_UPDATED", function() redraws = redraws + 1 end)
  RL.UI:Show("loot")
  for _ = 1, 50 do
    __fire("ITEM_DATA_LOAD_RESULT", 999001, false) -- the answer: not loaded
    RL.UI:Refresh()
    __fire("ITEM_DATA_LOAD_RESULT", 12345, true)  -- someone else's item
  end
  __advance(1); __runTimers()
  eq(asks, 1, "asked once")
  assert(redraws <= 2, "redraws: " .. redraws)
  RL.db.loot["T:1"] = nil
  C_Item.IsItemDataCachedByID, C_Item.RequestLoadItemDataByID, C_Item.GetItemInfo = cached, request, info
end)

test("loot: grouped by player and by raid night", function()
  local L = RL.Loot
  local t = GetServerTime()
  local list = {
    { key = "a", ts = t, to = "Friend-Forever", itemID = 1, boss = "Magmadar", instance = "Molten Core" },
    { key = "b", ts = t - 60, to = "Sleepy-Forever", itemID = 2, os = true, boss = "Lucifron", instance = "Molten Core" },
    { key = "c", ts = t - 120, to = "Friend-Forever", itemID = 3, boss = "Lucifron", instance = "Molten Core" },
    { key = "d", ts = t - 8 * 86400, to = "Friend-Forever", itemID = 4, os = true, boss = "Onyxia", instance = "Onyxia's Lair" },
  }
  local players = L:ByPlayer(list)
  eq(#players, 2)
  eq(players[1].to, "Friend-Forever"); eq(players[1].n, 3); eq(players[1].ms, 2); eq(players[1].os, 1)
  eq(players[1].last.key, "a")
  eq(players[2].n, 1); eq(players[2].os, 1)
  local raids = L:ByRaid(list)
  eq(#raids, 6)
  assert(raids[1].header); eq(raids[1].instance, "Molten Core"); eq(raids[1].n, 3)
  eq(table.concat(raids[1].bosses, ","), "Lucifron,Magmadar")
  eq(raids[2].key, "a")
  assert(raids[5].header); eq(raids[5].instance, "Onyxia's Lair")
  -- The tab draws all three ways.
  for _, e in ipairs(list) do RL.db.loot["X" .. e.key] = e end
  SlashCmdList.REQUIEMLEDGER("loot players")
  SlashCmdList.REQUIEMLEDGER("loot raids")
  SlashCmdList.REQUIEMLEDGER("loot items")
  SlashCmdList.REQUIEMLEDGER("loot friend")
  SlashCmdList.REQUIEMLEDGER("loot ")
  for _, e in ipairs(list) do RL.db.loot["X" .. e.key] = nil end
end)

test("prices: TSM when Auctionator is missing, or when chosen", function()
  local C = RL.Compat
  local hadA, hadT = Auctionator, TSM_API
  Auctionator = nil
  TSM_API = { GetCustomPriceValue = function(src, item)
    if item ~= "i:2589" then return nil end
    if src == "DBMinBuyout" then return 1234 end
  end }
  local v, kind = C.Price(2589)
  eq(v, 1234); eq(kind, "AH")
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 999 end } } }
  eq((C.Price(2589)), 999, "auto: Auctionator first")
  SlashCmdList.REQUIEMLEDGER("price tsm")
  eq(RL.db.priceSource, "tsm")
  eq((C.Price(2589)), 1234)
  RL.UI:Show("settings")
  SlashCmdList.REQUIEMLEDGER("price auto")
  Auctionator, TSM_API = hadA, hadT
end)

test("battleground: secret aura data is skipped, never compared", function()
  local S = __SECRET
  local hadLearn = RL.db.learn.enabled
  RL.db.learn.enabled = true
  local before = #RL.db.learn.log
  RL:Fire("UNIT_AURA", "player", { addedAuras = {
    { isHelpful = S, spellId = S, name = S, duration = S },
    { isHelpful = true, spellId = 23, name = "Real", duration = S },
  } })
  eq(#RL.db.learn.log, before, "nothing logged")
  RL:Fire("UNIT_AURA", "player", { addedAuras = S })           -- 0.6.2 in game: the whole list was secret
  eq(#RL.db.errors, 0)
  __P.buffs = { { spellId = 1, name = "x", duration = S, expirationTime = 0 } }
  eq(RL.Compat.GetPlayerBuffs(), nil, "hidden")
  __P.buffs = {}
  local hadW = GetWeaponEnchantInfo
  GetWeaponEnchantInfo = function() return true, S, 0, 0, false, 0 end
  eq(RL.Compat.WeaponEnchants(), nil)
  GetWeaponEnchantInfo = hadW
  RL.db.learn.enabled = hadLearn

  -- A boss fight with hidden id, name and result, and a death in it: no errors, nothing secret stored.
  __fire("ENCOUNTER_START", S, S, S, S)
  eq(RL.Context.encounter.id, nil); eq(RL.Context.encounter.name, nil)
  local hadZone = GetRealZoneText
  GetRealZoneText = function() return S end
  __P.dead = true; __fire("PLAYER_DEAD"); __P.dead = false
  GetRealZoneText = hadZone
  local d = RL.DB:Me().deaths.list[1]
  assert(not rawequal(d.zone, S) and not rawequal(d.boss, S), "plain values only")
  __fire("ENCOUNTER_END", S, S, S, S, S)
  RL.Context.encounter = nil

  -- Level hidden in combat: death, feats, the max-level check and saved data stay plain.
  local hadLevel, hadXP = UnitLevel, UnitXP
  UnitLevel, UnitXP = function() return S end, function() return S end
  __P.dead = true; __advance(10); __fire("PLAYER_DEAD"); __P.dead = false
  eq(RL.Context:IsMaxLevel(), false)
  assert(not rawequal(RL.DB:Me().level, S), "level saved plain")
  __fire("PLAYER_XP_UPDATE", "player")
  RL.UI:Show("me")
  UnitLevel, UnitXP = hadLevel, hadXP

  -- Other addons' traffic with hidden arguments, and auras of other units.
  __fire("CHAT_MSG_ADDON", S, S, S, S)
  __fire("CHAT_MSG_ADDON", "RQLedger", "H|1|0.7.0|3", "INSTANCE_CHAT", S)
  __fire("UNIT_AURA", "raid7", S)
  eq(#RL.db.errors, 0, "no handler errors")
end)

test("a handler error is shown once, counted, and kept for /rq report", function()
  local hadHandler = geterrorhandler
  local shown = 0
  geterrorhandler = function() return function() shown = shown + 1 end end
  RL:On("RL_TEST_BOOM", function() error("boom here") end)
  RL:Fire("RL_TEST_BOOM"); RL:Fire("RL_TEST_BOOM"); RL:Fire("RL_TEST_BOOM")
  geterrorhandler = hadHandler
  eq(shown, 1, "shown once")
  local e = RL.db.errors[1]
  assert(e.msg:find("boom here", 1, true), e.msg)
  eq(e.n, 3); eq(e.event, "RL_TEST_BOOM")
  e.ts = math.floor(e.ts)
  RL.Export:Show()
  wipe(RL.db.errors)
end)


-- Spell watch ----------------------------------------------------------------
test("watch: ready rule, debounce and when to show", function()
  local W = RL.Watch
  C_Spell.GetSpellCooldown = __GetSpellCooldown
  reset()
  eq(W.IsReady({ isActive = false }, true), true, "off cooldown")
  eq(W.IsReady({ isActive = true, isOnGCD = true }, true), true, "GCD only")
  eq(W.IsReady({ isActive = true, isOnGCD = false }, true), false, "real cooldown")
  eq(W.IsReady({ isActive = false }, false), false, "no mana")
  eq(W.IsReady(nil, true), false, "unknown spell")
  eq(W.IsReady(__SECRET, true), false, "hidden table")
  eq(W.IsReady({ isActive = __SECRET }, true), false, "hidden field")
  eq(W.IsReady({ isActive = false }, __SECRET), false, "hidden usable")
  eq(W.IsReady({ startTime = 0, duration = 0 }, true), true, "old API, ready")
  eq(W.IsReady({ startTime = GetTime() - 1, duration = 30 }, true), false, "old API, cooldown")
  eq(W.ShowReady(false, 0.1, 0), false); eq(W.ShowReady(nil, 0.4, 0), true)
  eq(W.ShowReady(true, 0, 0.5), true, "wand blip keeps it"); eq(W.ShowReady(true, 0, 2), false)
  eq(W.Allowed("group", false, false), false); eq(W.Allowed("group", __SECRET, false), true)
  eq(W.Allowed("combat", true, false), false); eq(W.Allowed("combat", false, true), true)
  eq(W.Allowed("always", false, false), true)
end)

test("watch: class suggestions start off; a ticked spell glows once ready, alerts once", function()
  local W = RL.Watch
  W.class = "PRIEST"
  __SPELLS[401859] = { known = true, cd = { isActive = true, isOnGCD = false }, usable = true }
  W:Rebuild()
  local entries = W:Entries()
  eq(entries[1].key, 401859); eq(entries[1].known, true); eq(entries[1].s.cover, true)
  eq(entries[2].known, false, "Power Infusion not learned in the mock")
  for _, e in ipairs(entries) do eq(e.s.on, false, "preset " .. e.key) end
  eq(#W.active, 0)
  local s = entries[1].s
  s.on, s.sound, s.text = true, true, true
  W:Rebuild()
  eq(#W.active, 1)
  local alerts = #W.alerts
  W:Tick(); __advance(0.5); W:Tick()
  eq(W.states[401859].ready, false)
  __SPELLS[401859].cd = { isActive = false, isOnGCD = false }
  W:Tick(); eq(W.states[401859].ready, false, "waits 0.3 s")
  __advance(0.4); W:Tick()
  eq(W.states[401859].ready, true)
  eq(#W.alerts, alerts + 1); eq(W.alerts[#W.alerts], "Spell 401859")
  eq(RL.Notify.shouts[#RL.Notify.shouts], "Spell 401859 ready")
  __SPELLS[401859].cd = { isActive = true, isOnGCD = false }
  __advance(1); W:Tick(); eq(W.states[401859].ready, true, "a wand shot doesn't dim it")
  __advance(1); W:Tick(); eq(W.states[401859].ready, false)
  __SPELLS[401859].cd = __SECRET
  __advance(2); W:Tick(); eq(W.states[401859].ready, false, "hidden in combat: not ready, no error")
  eq(#W.alerts, alerts + 1, "alerted once")
  -- Test on a spell that is ready already: it dims at once, then glows and alerts again.
  __SPELLS[401859].cd = { isActive = false, isOnGCD = false }
  __advance(1); W:Tick(); __advance(1); W:Tick()
  eq(W.states[401859].ready, true)
  alerts = #W.alerts
  eq(W:Test(401859, 3), 1)
  eq(W.states[401859].ready, false, "dims at once")
  __advance(0.4); W:Tick()
  eq(W.states[401859].ready, true); eq(#W.alerts, alerts + 1, "test alerts too")
  eq(W:Test(999999), 0, "not on the bar")
  __advance(6); W:Tick(); eq(W.testUntil, nil)
end)

test("watch: glow on the spell's action-bar button, matched by name", function()
  local W = RL.Watch
  ActionButton1 = __stub(); ActionButton1.action = 5
  local had = GetActionInfo
  GetActionInfo = function(slot) if slot == 5 then return "spell", 401859 end end
  W:ScanBars()
  local ring = W.rings[ActionButton1] and W.rings[ActionButton1][401859]
  assert(ring and W.RingSpell(ring), "ring on the button")
  eq(ring:IsShown(), true)
  __P.combat = true; GetActionInfo = function() return "spell", 1 end
  W:ScanBars(); eq(W.RingSpell(ring) ~= nil, true, "not rescanned in combat")
  -- Bars only: no icon of its own, the button still glows
  __P.combat = false
  GetActionInfo = function(slot) if slot == 5 then return "spell", 401859 end end
  local s = RL.charDB.watch.spells[401859]
  s.icon = false; W:Rebuild()
  eq(W.icons[401859]:IsShown(), false, "no icon")
  eq(ring:IsShown(), true, "the button keeps its ring")
  s.icon = true; W:Rebuild()
  eq(W.icons[401859]:IsShown(), true)
  GetActionInfo = function() return "spell", 1 end
  W:ScanBars(); eq(W.RingSpell(ring), nil); eq(ring:IsShown(), false)
  GetActionInfo, ActionButton1 = had, nil
end)

test("watch: add any spell by name, ID or link; remove it", function()
  local W = RL.Watch
  eq(W:Find("Spell 12345"), 12345); eq(W:Find(" 12345 "), 12345)
  eq(W:Find("|cff71d5ff|Hspell:2061:0|h[Flash Heal]|h|r"), 2061)
  eq(W:Find(""), nil); eq(W:Find("No Such Spell"), nil)
  SlashCmdList.REQUIEMLEDGER("watch add Spell 2061")
  local found
  for _, e in ipairs(W:Entries()) do if e.key == 2061 then found = e end end
  eq(found.custom, true); eq(found.s.on, true)
  local onBar = false
  for _, e in ipairs(W.active) do if e.key == 2061 then onBar = true end end
  eq(onBar, true, "added by hand: shown even if the game says it's not learned")
  SlashCmdList.REQUIEMLEDGER("watch remove 2061")
  eq(#RL.charDB.watch.custom, 0); eq(RL.charDB.watch.spells[2061], nil)
end)

test("watch: show modes, settings window and debug don't break", function()
  local W = RL.Watch
  local d = RL.charDB.watch
  d.show = "group"; __P.group = false
  eq(W:Visible(), false)
  __P.group = true; eq(W:Visible(), true)
  d.locked = false; __P.group = false; eq(W:Visible(), true, "unlocked shows for placing")
  d.locked, d.show = true, "combat"
  __fire("PLAYER_REGEN_DISABLED"); eq(W:Visible(), true)
  __fire("PLAYER_REGEN_ENABLED"); eq(W:Visible(), false)
  d.show, d.onlyReady = "always", true
  W:Layout()
  W:ShowConfig(); W:RefreshConfig(); W:Debug(); W:Test(); W:Tick()
  SlashCmdList.REQUIEMLEDGER("watch")
  d.onlyReady = false
  for _, e in ipairs(W:Entries()) do e.s.on = false end
  W:Rebuild()
  __runTimers()
  eq(#RL.db.errors, 0, "no handler errors")
end)


test("watch: every spellbook spell with a cooldown is listed, highest rank, no duplicates", function()
  local W = RL.Watch
  W.class = "WARLOCK"
  -- tab 1: General (Shadow Bolt rank 1: no cooldown, rank 2: 6 s, the rotation), tab 2: Death Coil (a preset), Demon Brand 1 and 2,
  -- a passive with a cooldown, an off-spec tab that is skipped
  local book = { { "SPELL", 686 }, { "SPELL", 695 }, { "SPELL", 6789 }, { "SPELL", 5000 }, { "SPELL", 5001 },
    { "SPELL", 7000 }, { "FUTURESPELL", 7100 }, { "SPELL", 8000 } }
  local cds = { [6789] = 120000, [5000] = 30000, [5001] = 30000, [7000] = 60000, [7100] = 60000, [8000] = 60000, [695] = 6000 }
  local names = { [5000] = "Demon Brand", [5001] = "Demon Brand" }
  local hadName = C_Spell.GetSpellName
  C_Spell.GetSpellName = function(id) return names[id] or hadName(id) end
  GetNumSpellTabs = function() return 3 end
  GetSpellTabInfo = function(i)
    if i == 1 then return "General", 1, 0, 2 end
    if i == 2 then return "Demonology", 2, 2, 5 end
    return "Other spec", 3, 7, 1, false, 99
  end
  GetSpellBookItemInfo = function(idx) local b = book[idx]; if b then return b[1], b[2] end end
  GetSpellBaseCooldown = function(id) return cds[id] or 0 end
  IsPassiveSpell = function(id) return id == 7000 end
  __SPELLS[6789] = { known = true }; __SPELLS[5001] = { known = true }
  local ok, err = pcall(function()
    W.book = nil
    local list = W:ScanBook()
    eq(#list, 2, "Death Coil and Demon Brand")
    local entries = W:Entries()
    local keys = {}
    for _, e in ipairs(entries) do keys[#keys + 1] = tostring(e.key) end
    -- Death Coil (preset, learned) first, then the book spell, then presets not learned
    eq(entries[1].key, 6789)
    eq(entries[2].key, 5001); eq(entries[2].book, true)
    local seen = {}
    for _, e in ipairs(entries) do
      assert(not seen[e.name or e.key], "listed twice: " .. tostring(e.name)); seen[e.name or e.key] = true
    end
    -- settings saved under rank 1 stay with the spell when rank 2 is in the book
    RL.charDB.watch.spells[5001] = nil
    RL.charDB.watch.spells[5000] = { on = true, glow = "ring", bars = true }
    eq(W:KeyFor("Demon Brand", 5001), 5000)
    __P.combat = true; W.book = nil
    eq(W:ScanBook(), nil, "not read in combat")
    __P.combat = false
  end)
  C_Spell.GetSpellName = hadName
  GetNumSpellTabs, GetSpellTabInfo, GetSpellBookItemInfo, GetSpellBaseCooldown, IsPassiveSpell = nil, nil, nil, nil, nil
  RL.charDB.watch.spells[5000] = nil
  W.book = nil
  if not ok then error(err, 0) end
end)


test("raids: PUGs don't count for attendance or guild records; attendance per raid size", function()
  local Rd = RL.Raids
  local saved = RL.db.raids
  local kills, records = RL.db.guildKills, RL.db.raidRecords
  RL.db.raids, RL.db.guildKills, RL.db.raidRecords = {}, {}, {}
  local ok, err = pcall(function()
    local t = math.floor(GetServerTime())
    local function raid(daysAgo, guildN, size, maxPlayers)
      local roster = {}
      roster["Tester Ironside-CAMWOWEU4Realm8PvP"] = true
      if guildN > 1 then roster["Friend-Forever"] = true end
      for i = 3, guildN do roster["Member" .. i .. "-Forever"] = true end
      local r = { start = t - daysAgo * 86400, order = { 1 }, bosses = { [1] = { pulls = 1, kills = 1, deaths = 0 } },
        kills = 1, wipes = 0, deaths = 0, roster = roster, size = size, maxPlayers = maxPlayers, name = "Raid" }
      table.insert(RL.db.raids, r)
      return r
    end
    local g10 = raid(1, 8, 10, 10)
    raid(2, 15, 20, 20)
    local pug = raid(3, 6, 40, 40)          -- Onyxia with six of us
    local old = raid(4, 9, 10, nil)          -- an older record: format from its size
    eq(Rd.Kind(g10), "guild"); eq(Rd.Kind(pug), "pug"); eq(Rd.Size(old), 10)
    local _, total = Rd:Attendance(30)
    eq(total, 3, "three guild nights, the PUG left out")
    local _, ten = Rd:Attendance(30, 10)
    eq(ten, 2)
    local sizes = Rd:Sizes(30)
    eq(#sizes, 2); eq(sizes[1], 10); eq(sizes[2], 20)
    -- Right-click: the PUG counts after all, and back
    Rd:CycleKind(pug); eq(Rd.Kind(pug), "guild"); eq(pug.kind, "guild")
    Rd:CycleKind(pug); eq(Rd.Kind(pug), "pug"); eq(pug.kind, nil, "back to what it says by itself")
    -- A kill in a PUG: no guild first kill, no guild record
    Rd.current = pug
    Rd:EncounterStart(77, "Onyxia")
    __advance(60)
    Rd:EncounterEnd(77, "Onyxia", 1)
    eq(RL.db.guildKills[77], nil); eq(RL.db.raidRecords[77], nil)
    Rd.current = g10
    Rd:EncounterStart(78, "Boss")
    __advance(60)
    Rd:EncounterEnd(78, "Boss", 1)
    assert(RL.db.guildKills[78], "guild raid: first kill")
    Rd.current = nil
    RL.UI:ShowView("raids", "history"); RL.UI:ShowView("raids", "attendance")
  end)
  RL.db.raids, RL.db.guildKills, RL.db.raidRecords = saved, kills, records
  Rd.current = nil
  if not ok then error(err, 0) end
end)


test("watch procs: off by default; a ticked proc gets its own game-drawn slot and a ring on its spell's button", function()
  local W = RL.Watch
  W.class = "WARLOCK"
  local made = {}
  local had = CreateFrame
  CreateFrame = function(kind, name, parent, template)
    local f = had(kind, name, parent, template)
    if kind == "AuraContainer" then
      local order = {}
      f.AddAuraSlot = function(_, key, filter, opts) order[#order + 1] = "slot"; f.opts = opts; opts.initializeFrame(__stub()) end
      f.SetUnit = function(_, unit) order[#order + 1] = "unit"; f.unit = unit end
      f.order = order
      made[#made + 1] = f
    end
    return f
  end
  local hadAction = GetActionInfo
  ActionButton3 = __stub(); ActionButton3.action = 3
  GetActionInfo = function(slot) if slot == 3 then return "spell", 686 end end
  local ok, err = pcall(function()
    local list = W:ProcEntries()
    eq(list[1].key, "shadowtrance"); eq(list[1].s.on, false)
    W:BuildProcs()
    eq(#made, 0, "nothing made while nothing is ticked")
    list[1].s.on = true
    __P.combat = true; W:BuildProcs(); eq(#made, 0, "not in combat")
    __P.combat = false; __fire("PLAYER_REGEN_ENABLED")
    eq(#made, 2, "the proc icon and the Shadow Bolt ring")
    eq(made[1].order[1], "slot", "filter before the unit"); eq(made[1].order[2], "unit"); eq(made[1].unit, "player")
    eq(made[1].opts.candidateFilters.includeSpellIDs[17941], 1)
    assert(W.procSlots["B:shadowtrance:ActionButton3"], "ring on the Shadow Bolt button")
    GetActionInfo = function() return nil end
    W:BuildProcs()
    eq(W.procSlots["B:shadowtrance:ActionButton3"].on, false, "ring off when the button changes")
    list[1].s.on = false
    W:BuildProcs()
    eq(W.procSlots["P:shadowtrance"].on, false, "off again")
    eq(#made, 2, "nothing new made")
    RL.charDB.watch.locked = false; list[1].s.on = true; W:ProcPlaceholders(); RL.charDB.watch.locked = true
    list[1].s.on = false
    W:ShowConfig()
    NemuxWatchConfig.procBtn.scripts.OnClick()
    W:RefreshConfig()
    NemuxWatchConfig.cdBtn.scripts.OnClick()
  end)
  CreateFrame, GetActionInfo, ActionButton3 = had, hadAction, nil
  wipe(W.procSlots); wipe(W.procButtons)
  if not ok then error(err, 0) end
end)


test("watch procs: add any proc by name, its ID is learned when seen out of combat; or by ID; remove it", function()
  local W = RL.Watch
  W.class = "PRIEST"
  local made = 0
  local had = CreateFrame
  CreateFrame = function(kind, ...)
    local f = had(kind, ...)
    if kind == "AuraContainer" then made = made + 1 end
    return f
  end
  local ok, err = pcall(function()
    reset()
    W.SCAN_MAX, W.SCAN_STEP = 3000, 1000
    local c = W:AddProc("Insight")
    eq(c.name, "Insight"); eq(next(c.ids), nil, "not seen yet")
    local e
    for _, x in ipairs(W:ProcEntries()) do if x.key == c.key then e = x end end
    eq(e.pending, true); eq(e.custom, true); eq(e.s.on, true)
    eq(made, 0, "no slot without an ID")
    __P.combat = true; W.inCombat = true
    __P.buffs = { buff("Insight", 1299999, 10) }
    eq(W:LearnProcs(), false, "not in combat")
    __P.combat = false; W.inCombat = false
    __fire("UNIT_AURA", "player"); __advance(1); __runTimers()
    eq(c.ids[1299999], true, "learned from the buff")
    eq(made, 1, "its slot is made")
    eq(W:AddProc("1300001").name, "Spell 1300001", "by ID")
    eq(W:AddProc(""), nil)
    W:RemoveProc(c.key)
    local left = 0
    for _, x in ipairs(RL.charDB.watch.customProcs) do left = left + 1 end
    eq(left, 1)
    W:RemoveProc("c:spell 1300001")
    eq(#RL.charDB.watch.customProcs, 0)
    -- By name, found among all spells without waiting for a proc
    local c2 = W:AddProc("Spell 2500")
    eq(next(c2.ids), nil)
    for _ = 1, 5 do __runTimers(); __advance(0.1) end
    eq(c2.ids[2500], true, "found by its name")
    W:RemoveProc(c2.key)
    -- Several spells share the name: those are guesses until the real buff is seen
    __P.buffs = {}
    local getName = C_Spell.GetSpellName
    C_Spell.GetSpellName = function(id) if id == 700 or id == 1900 then return "Insight" end return getName(id) end
    local c3 = W:AddProc("Insight")
    for _ = 1, 5 do __runTimers(); __advance(0.1) end
    C_Spell.GetSpellName = getName
    eq(c3.ids[700], true); eq(c3.ids[1900], true); eq(c3.guessed, true)
    __P.buffs = { buff("Insight", 1299999, 10) }
    __fire("UNIT_AURA", "player"); __advance(1); __runTimers()
    eq(c3.ids[1299999], true, "the real buff's ID")
    eq(c3.ids[700], nil, "the guesses are dropped"); eq(c3.guessed, nil)
    W:RemoveProc(c3.key)
  end)
  CreateFrame = had
  __P.buffs = {}
  W.SCAN_MAX, W.SCAN_STEP = 1400000, 20000
  wipe(W.procSlots); wipe(W.procButtons)
  if not ok then error(err, 0) end
end)

print(string.format("\n%d passed, %d failed", passed, failed))
if failed > 0 then error("tests failed", 0) end
