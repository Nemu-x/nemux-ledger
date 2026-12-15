# Nemux Ledger 0.10.1

**Innervate, asked for like Power Infusion**
- When a druid assigns you Innervate (or a priest Power Infusion), a card appears on your screen. Click it and the macro that asks for the buff is on your cursor. It is still in Raids → **Assign** too.
- The macro whispers your druid, in combat too, and their screen says NOW right away. There is nothing to wait for, unlike Arcane Power.
- In combat the game hides who whispered and what, so any whisper could set off the alert. Now the macro sends two whispers in one press and only such a pair counts: a single whisper from anyone does nothing. Both players need this version; your macro updates itself when you log in.
- The druid gets one NOW per request. Before, the whisper and the addon message could each set it off.
- **YOU GET INNERVATED**: a big popup with the time left while Innervate is on you. The game itself draws it from the buff, so it needs no whisper and any druid will do, with or without the addon. It is meant to show in combat too; tell us if it does not. `/rq inn test` shows what it looks like.
- If another druid or priest takes over, your macro now whispers the new one. In combat it changes after the fight.

**Recipe tracker**
- Each tracked recipe now has its own reagents under it, instead of one mixed list. A reagent two recipes share is counted for the first one first. A recipe with everything in your bags says "ready".
- Right-click a recipe to untrack it, left-click for one more, shift-right-click for one less. The tracker shows a short reminder at the bottom.

# Nemux Ledger 0.10.0

**Spell watch**
- Icons for the spells you pick. An icon glows when its spell is ready to cast: off cooldown and enough mana. It works in combat. Set it up with **Watch cooldowns** on the Me tab, or type `/rq watch`.
- Every spell in your spellbook with a cooldown is listed, Forever's own spells too (such as Demonic Brand), plus suggestions for each class (for priests: Prayer of Mending, Power Infusion, Inner Focus, Fear Ward and more). All are off until you tick them. Any other spell can be added by name, by spell ID, or with `/rq watch add` and a shift-clicked spell.
- For each spell you choose the glow (proc glow, gold ring, flash, sparkles), a gold ring on its buttons on the default action bars, a sound and an on-screen "ready" text. Untick **Icon** to leave out the icon, so only the action-bar button glows.
- **Out**, on by default for Prayer of Mending: while your PoM is still on someone, the icon is covered and shows who has it, how long it has left and how many jumps. The glow shows only once it's done.
- Show the icons always, only in a group or only in combat. "Only when ready" hides the icons that are on cooldown. Tick "Move icons" to drag them, and change their size.
- `/rq watch test` makes every icon glow for 5 seconds. `/rq watch debug` prints what the game reports for each spell.
- **Procs**: switch the window to Procs and tick the ones you want, such as Clearcasting, Shadow Trance, Missile Barrage or Infusion of Light. The game itself draws the proc's icon while the buff is on you, with its time left and stacks, in combat too. With **Bars**, the spell the proc is for gets a gold ring on your action bar.
- A proc that isn't listed, such as a weapon enchant's: add its buff by name or spell ID in the Procs list. Added by name, the addon looks up every spell with that name in the background, so it works right away. The first time the buff is on you out of combat, the addon learns its exact ID.
- Overpower, Revenge, Riposte, Counterattack and Mongoose Bite are among the suggestions: they glow while they can be used.
- The ready check and the "Out" cover follow PoM Ready by Emet (MIT).
- The list of procs and their buff IDs comes from ProcDoc.

**Raids: guild raids and PUGs**
- A raid counts as a guild raid when at least half of it is from the guild. A PUG, like an Onyxia 40 with five of you in it, stays in History marked **PUG**, but no longer counts for attendance, guild records or guild first kills.
- Got it wrong? Right-click a raid in History to count it as a guild raid or a PUG.
- History shows each raid's size (10, 20, 40). Attendance can show all guild raids or only one size: the button above the list switches between them.

# Nemux Ledger 0.9.2

**Click to eat**
- Click a food, flask, elixir, weapon oil or Sleeping Bag icon in the HUD to use it. Food is picked like other food addons do: the strongest food you are high enough level to eat, the smaller stack first on a tie. Hover the icon to see which one. `/rq ignore` keeps an item from being picked.
- Food that is not on the addon's list is found too, when its tooltip says it makes you Well Fed.
- Clicking works out of combat only.

**Icons style without a frame**
- The HUD's icons style no longer draws a panel or a coloured border: only the icons, with the time left under a buff that runs out.

# Nemux Ledger 0.9.1

**Guild map fixes**
- Guild mates' dots were drawn under the map itself and could not be seen. They now sit above the map's own layers.
- Dots use the game's group-member dot in the class colour, a little smaller on the continent map. Members in your group get no dot: the game shows them already.
- Positions go out right away instead of waiting behind the recipe sync after login, and every 10 seconds while you move.
- After login the addon asks the guild where everyone is, so dots show up at once instead of within two minutes.
- `/rq map` now shows who is where and when their position came in, to see where it stops. `/rq map on` and `/rq map off` turn the dots on and off.

# Nemux Ledger 0.9.0

**Guild mates on the world map**
- Guild mates with Nemux Ledger show on your world map as dots in their class colour. Hover a dot for their name, level and zone.
- It is on by default. Untick **On world map** in the Guild tab, or type `/rq map`. `/rq map share off` stops sending your own position.
- Nothing is sent from dungeons, raids, battlegrounds or arenas.

**Crafting requests you can't miss**
- A new request for you shows a card on screen with a sound. Click it to open Orders. Accepted, done and declined requests show one too.
- After login, a card says how many requests are waiting for you.
- Orders is split into sections: for you to craft, your requests, open in the guild, finished. Rows have the item icon, a bag icon when the requester brings the reagents, and how long ago the request changed. Rows waiting for you are highlighted.
- Requests made while you were on a battleground now reach you when you leave it.

**Loot, grouped**
- The Loot tab has three views. **Items** lists every award. **Players** shows who got how many, main spec and off spec; hover for their items, click to see only theirs. **Raids** groups awards by raid night, with the bosses.
- `/rq loot players` and `/rq loot raids` open them directly.

**Raid test**
- `/rq demo raid` plays a raid night in about half a minute inside demo mode: a ready check, a wipe, two kills with a guild record, deaths, and loot from RCLootCouncil and Gargul. It goes through the same code as a real raid, and your real data is not touched.

**Power Infusion and Innervate**
- Druids: the Innervate macro now whispers the player "Innervate on you!", and their Nemux Ledger shows who gave it. A second macro, **(any)**, casts it on your target or yourself and says so in party or raid chat.
- In combat the game hides who whispered. Before, any whisper started the alert. Now it starts only when your assigned player is in your group, never on a battleground, and not when the game shows the whisper is from someone else.

**Fixes**
- Loot tab: the game no longer freezes for a moment, again and again, when an item's data does not load. The addon asked for it on every redraw, and every answer from the game started another redraw.
- Battlegrounds: the error in Blizzard_RaidWarning "tainted by RequiemLedger" is gone. Reminders, feats and the "NOW" alert now use the addon's own on-screen text instead of the game's raid warning frame.

# Nemux Ledger 0.8.0

**Buff assignments: Power Infusion and Innervate**
- Raids → **Assign**: priests give Power Infusion, druids give Innervate. Press **Target** to give it to your target, or type `/rq assign pi <name>`.
- **Macro** makes a macro on your cursor. The giver's macro casts the buff on their player with one key, with no targeting. The receiver's macro asks for it. For mages it casts Arcane Power and asks in the same press.
- When asked, the giver gets a big alert with a countdown. It shows NOW with a sound and a raid warning when the mage's Arcane Power ends, or right away.
- If the game blocks addon messages during a boss fight, the request goes as a plain whisper instead.

**Prices from TradeSkillMaster**
- Recipe costs can come from TSM as well as Auctionator. Settings → **Prices**: Auto (Auctionator first, then TSM), Auctionator or TSM. Or type `/rq price`.

**Fixes**
- Battlegrounds: Lua errors after buffs changed are gone. The game hides aura data there, and the addon compared it before checking. Weapon buffs and buff durations are now checked the same way.
- Boss fights and battlegrounds: hidden boss names, results and zone names are no longer compared or saved.
- Combat: a hidden player level no longer breaks feats, the max-level check or saved data after a death. Other addons' battleground messages with hidden details are skipped.
- Lighter: only your own unit events are listened to, nothing is checked in combat, and honor kills, guild messages and window redraws are bundled into one check every few seconds.
- Learn mode (for testers) now does nothing at all unless you turn it on with `/rq learn on`.
- If an error does happen, it is shown once instead of flooding the screen, and `/rq report` lists the last ones so they can be sent.
- Cooldowns: enchants, rods and oils no longer show up as "Ready". The global cooldown after a craft was taken for a profession cooldown.

# Nemux Ledger 0.7.0

**Guild crafters, offline too**
- Professions → Guild crafters is now the first view, and it lists offline members too. Tick **Show offline** to see them.
- Offline members show their real skill once their Nemux Ledger has shared it. Skills are now kept between sessions.
- A profession with nobody online still gets its own heading.

**Crafting requests**
- In a guild mate's recipe book, press **Request** to ask them for a craft. Press it again for one more.
- Professions → **Orders** lists your requests and the ones you can craft, with Accept, Decline, Done and Cancel buttons.
- Crafters who were offline get the request when they log in. You see each step in chat. The craft and the trade still happen in the game, by hand.

**Profession cooldowns**
- Professions → **Cooldowns** shows Mooncloth, transmutes and the Salt Shaker for all your characters and for guild mates.
- "Ready again" appears in chat when one of yours is ready.
- New cooldown recipes on Forever are picked up when the game shows them in your profession window.

**Raid Center** (new Raids tab)
- **History**: every raid you join, with kills, wipes, time and deaths. Hover a raid to see each boss.
- Guild first kills and new guild speed records are announced in chat.
- **Attendance**: raid nights per guild member over the last 30, 60 or 90 days.
- **Ready check**: members with Nemux Ledger report their food, flask, elixir, weapon buff and potions when a ready check starts.

**Guild Chronicle**
- Boards now has a **Chronicle**: guild first kills, level caps, feats, new and departed members, finished crafting requests, and guild death milestones.
- An event is listed once, however many members saw it. People who were offline catch up when they log in.

**Member profiles**
- Click a member in the Guild tab (or in raid attendance) to open their profile: deaths, this week, feats, honor kills, raid nights, professions with recipe counts, cooldowns, leaderboard titles, latest feats and recent chronicle lines.
- It works while they are offline. Click a profession to open their recipe book.

**More fun**
- 40 new feats (73 in all), including raid ones (be there for a guild first kill, kill a boss after 5 wipes), crafting requests and profession cooldowns.
- About 100 new death phrases and new milestones up to 1000 deaths.
- Five colour themes in Settings, switched instantly: Requiem, Alliance, Midnight, Emerald Dream, Blood and Iron.
- A one-time reminder to open each profession window once, so your recipes are shared. It is said once in chat; the Professions tab keeps a quiet hint.

**Fixes**
- View buttons, check boxes and footer notes no longer overlap the column headers or each other (Professions, Feats, Guild, Boards, Deaths, Settings, Loot, Me).

- `/rq demo` shows a made-up guild for screenshots. Nothing is saved or sent, and `/rq demo` again brings your guild back.

New commands: `/rq orders`, `/rq cd`, `/rq raids`, `/rq profile [name]`, `/rq demo`.

# Nemux Ledger 0.6.2

**Guild mates' recipe books**
- In Professions → Guild crafters, click a member to open **their recipe book** for that profession. It works even when they are offline.
- The book is laid out like the game's profession window: recipes grouped in collapsible categories on the left (with icons, quality colours and a green dot when your bags hold the reagents), the chosen recipe on the right with its reagents (bags, bank and how many are needed), the approximate cost, who else knows it, and a Track button.
- Categories are the game's own for professions you have (read when you open your window). For other professions they come from what the recipe makes (Parts, Explosives, Chest, Potion...) and, for enchants, from the slot.
- Hover a recipe for the game's tooltip of the item. Shift-click it to link it in chat. Search inside the book, « Back returns to the list.
- Member rows show how many recipes are known ("29 recipes »"), or "not synced" when the member hasn't shared yet: they need Nemux Ledger and to open that profession window once.
- **Shift-click** a member to try the game's own profession window. Forever doesn't always answer this, which is why the addon's own book is the default.
- Fixed: a guild mate's profession window shown by the game could be read as your own recipes.
- The secondary profession cards are wider, so "First Aid", "Fishing" and "Cooking" are no longer cut off.

# Nemux Ledger 0.6.1

**New Professions tab**
- Your professions are shown as cards: two main professions with skill bars, plus Cooking, First Aid and Fishing.
- **Click a card to open that profession window.** Click it again to close it. The card of the open window has a crimson border.
- Gathering skills (Herbalism, Skinning, Fishing) have no window to open. Professions can't be opened in combat.
- Recipe search ("who can craft...") and the guild crafters list moved here from the Guild tab. The Guild tab now shows the members list only.
- The profession bars on the Me tab can be clicked too.
- `/rq profs` opens the tab. `/rq recipes <name>` searches recipes, as before.

# Nemux Ledger 0.6.0

**RCLootCouncil integration**
- The loot log now follows RCLootCouncil live on WoW: Forever. Every raid member with RCLootCouncil sees each award as it happens, not only the master looter.
- The Response column shows RCLootCouncil's own response and colour (Mainspec, Offspec, Minor Upgrade, ...).
- The item tooltip shows council votes, the note, the boss and raid, and who handed the item out.
- Awards that are deleted or edited in RCLootCouncil's history window are updated here too.
- Personal loot and bonus rolls are left out.

**Minimap button**
- It now uses the standard LibDBIcon library. Minimap button bags pick it up as "Nemux Ledger" instead of showing a warning about a custom button.
- Your button position is kept.

**Window**
- A new header with the emblem inside the frame and a flat close button.
- Tabs now look like tabs.
- Selected buttons are highlighted in crimson instead of fading the others.
- Flat search fields with placeholder text.
- The background is more opaque, so other UI no longer shows through.
- The Boards tab is tidied up: the "Remind on reset" option no longer sticks out of the window, and names in the guild death feed are no longer cut off.
