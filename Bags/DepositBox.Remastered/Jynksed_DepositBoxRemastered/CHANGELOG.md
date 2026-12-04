# Changelog

## 0.9.17 - Renamed folders
- Folders are now Jynksed_DepositBoxRemastered (+ _Bagnon, _Baganator,
  _Junk). AddOns list: "DepositBox Remastered - isJynksed", plugins
  "Plugin : Bagnon / Baganator / Junk", grouped under the main addon
  (## Group fixed), all in Bags & Inventory. Window, chat and /dbox are
  unchanged. (0.9.16 "Redux" names replaced.)
- Saved data is still the variable DepositBoxRemasteredDB, so renaming
  WTF\Account\<account>\SavedVariables\DepositBoxRemastered.lua to
  Jynksed_DepositBoxRemastered.lua keeps everything (all characters,
  profiles, Junk settings).

## 0.9.15 - Mail loans fixes
- Postage is now read before the mail is sent (the game clears the form as
  it sends, so 0.9.14 read 0 and saved no note). Sender gets a chat line:
  "Postage X noted for <name>".
- "Take as loan" now shows on every letter from your own characters (not
  just ones with gold or a postage note); it says so if there's nothing
  to take.
- /dbox diag: mail loan status (tick, waiting postage notes, hooks, and
  each "Owed to" box).

## 0.9.14 - Debts and mail loans
- Window: new Debt row - "Debt [g][s][c] owed to [box] [Add debt]". Records
  that your Purse owes that box the amount without moving any gold; it's
  repaid from tax like a loan and merges with an existing Purse loan to
  that box.
- Mail loans from your other characters (same account), only when asked:
  - Inbox: "Take as loans" tick on the panel next to Pay from. While on,
    gold taken from your characters' mail (one at a time or Open All) is
    a loan. Unticks when the mailbox closes.
  - Opened letter: "Take as loan" button (left of Reply).
  - The gold goes into your Purse untaxed; a box "Owed to <name>" (0%,
    goal = what you still owe) gets a debt, repaid from tax.
  - Cash on Delivery payments are never loans.
- Postage: mailing one of your characters notes the postage for them;
  if they take that letter as a loan it's added to what they owe.
- Options > Loans: "Mail loans [20]% of the loan repayments" - comes off
  the top for "Owed to" boxes (shared evenly); spare goes to other loans;
  if they're the only loans left they get it all.
- Paying back: Send Mail tab shows "Repay <name>" (right-click for the next
  character): fills in the name and the box's gold and sets Pay from to
  the box. Any amount; paying from an "Owed to" box is never a new loan.
  When everything's paid back the box is removed.
- "Owed to" boxes never take overflow, aren't brush targets, stay at 0%,
  and are left alone by profiles. Forgiving their debt lowers the goal.

## 0.9.13
- Pay from panel now sits under the tab row on windows with tabs along
  the bottom (Auction House incl. Auctionator's tabs, mailbox, bank, guild
  bank, vendor fallback), so it no longer covers the tabs.

## 0.9.12 - Pay from on every shop window
- New "Pay from" dropdown on every gated window: vendor, trainer, flight
  map, mailbox, trade, bank, guild bank, Auction House, barber, stable,
  and NPC gossip / quests that cost gold. Lists Purse, each box (with its
  balance) and Savings, plus an "as loan" tick. Same setting as the Pay
  from button and "as loan" tick in the DepositBox window.
- Trainer: sits between the gold box and Train. Vendor: in the bottom-left
  space (below the window if the vendor shows extra currencies). Barber:
  above Accept. Others: a small panel under the window. If a bag addon
  replaced the window (bank/guild bank), it floats - drag it to move.
- While paying from a box, gold displays show Purse + that box (what you
  can spend). Hover the dropdown for the breakdown.
- Closing the shop window still goes back to Purse; the bank, gossip and
  quest windows now do too. Going from an NPC's chat to their shop keeps
  your choice.

## 0.9.11
- Purse shortfalls: "Borrow when my purse can't pay" tick box switches it
  off completely (purchases the purse can't cover are blocked as usual).
  The lender list is kept, greyed out, and comes back when ticked again.

## 0.9.10 - Loans section, repayment modes
- Options: new "Loans" section holds "Loan repayments % of the tax" (moved
  from Tax), the new "Repay loans" choice, and the Purse shortfalls list.
- Repay loans: By box % (default - weighted by each lender's %, like
  tax), In box order (one loan at a time, lenders in list order), Evenly.
- New "1st" tick on each box: loans owed to it are repaid before any
  others, whatever the mode (several: highest in the list first).
- Tooltips updated: loan rows show the mode and "repaid first"; "as loan",
  repayment %, mode choices and the 1st tick explain themselves.

## 0.9.9 - purse shortfalls
- New Options section "Purse shortfalls": a priority list of lenders
  (boxes or Savings) - pick from the dropdown and Add; ^ v to reorder, X to
  remove. When your purse can't pay for a gated purchase, the purse pays
  what it has and the rest is borrowed from the list in order (each gives
  what it can), recorded as loans (merged per lender) and repaid from
  income. If the whole list can't cover it, it's blocked as usual. Chat
  says what was borrowed. "Pay from" overrides it. Profiles keep the list
  by box name.

## 0.9.8
- Expanded tooltip (Ctrl, or the floating purse box) lists active loans
  under the boxes: "Mount » Purse  1s 17c" (lender » borrower, still owed).

## 0.9.7
- Loans: the Forgive X sits at the left edge (where Purse / Deposit Box show
  their %), and loan names start where "Purse" and "Deposit Box" start, so
  they have more room.

## 0.9.6
- Loans: the Forgive X moved to the % column at the start of the row, so
  it no longer runs off the window and [original amount] shows in full.
  Loan names line up with the box names.

## 0.9.5
- Loans get their own section between Total Gold and Transfer, styled like
  the boxes: "Purse owes Mount : 1s 17c  (0%)  [1s 17c]" - what's owed with
  coin icons, % paid back coloured red -> green, original amount in grey.
  Hover a row for details. X = Forgive loan (click twice).
- "as loan" tick box now sits on the amount row:
  [ ] as loan  [g][s][c]  [Transfer]

## 0.9.4 - "as loan"
- The Borrow line is gone. Instead an "as loan" tick box under Transfer:
  ticked, a Transfer is recorded as a loan (To borrowed it from From;
  "All by %" records one loan per place it took from), and anything bought
  while paying from a box is a loan the Purse owes that box. The Transfer
  button reads "Loan" and Pay from shows "(loan)" while it's ticked; it
  stays ticked until you untick it.
- More borrowing between the same two places adds to that loan instead of
  starting a new one, so it keeps one share of the repayments.

## 0.9.3 - loans, Auction House gold
- Borrow (Deposit Box window): "Borrow [box] from [box]" - any box, Savings
  or the Purse on either side. Moves the gold like a transfer and records a
  loan. Loans list shows what's still owed; X cancels (click twice).
- Options, next to the tax: "Loan repayments [20] % of the tax". On every
  income that share of the tax is split evenly over the active loans and
  paid back to the lenders (repaid gold follows the lender box's overflow
  setting if it's full); the rest goes to the boxes as normal. Paid-off
  loans close; spare goes to the other loans, then the boxes.
- Auction House window's gold display now shows your Purse (it's
  Blizzard's own display - this fixes it with or without Auctionator).
- /dbox diag shows loans and the Auction House display state.

## 0.9.2
- Brush: now sits above the Savings row's hover area, so its tooltip and
  clicks always work. Clearer tooltip: shows the Savings amount, your real
  purse / tax %, and the actual boxes right-click and Alt+right-click
  would pick. The Savings row's tooltip mentions the brush.

## 0.9.1 - brush clicks
- Brush next to Savings (icon 655994), single clicks, no confirmation:
  Click = like new income (purse % to Purse, tax % split by box %);
  Alt+click = all of Savings split by box %;
  Right-click = all of Savings into the box with the lowest goal;
  Alt+right-click = all into the box with the highest goal.
  % modes follow the income rules (Savings keeps its own %, full boxes
  overflow by their setting). Right-clicks never pick a box without a goal
  or a full box; past its goal, the box's overflow setting decides.

## 0.9.0
- Fair rounding: tax is split into whole coppers by %, and the spare
  coppers go to the boxes that lost most to rounding (ties: higher in the
  list). Savings no longer collects every box's rounding leftovers - with
  Savings at 0% it gets none.
- Brush button next to Savings in the Deposit Box window: shares Savings
  out between your boxes by their splits ("All" boxes first, full boxes
  skipped, nothing past a goal). Click twice; chat lists what moved.

## 0.8.9 - "All" boxes
- New "All" tick box on each box: a ticked box takes ALL of the tax,
  ignoring every %. Several ticked: the highest in the list goes first;
  when it reaches its goal the next ticked box takes over (an income that
  fills one part-way spills straight into the next). When every ticked box
  is full, the normal % splits apply again.
- Deposit Box window: the box taking everything shows "all"; the other
  percentages are dimmed meanwhile. Profiles include the ticks.

## 0.8.8 - options fit
- Options fit the panel again: narrower box rows with a small red X to
  delete a box (it was pushed off the edge); "Only for income of at least"
  on its own line; short gate names (full description in each tooltip);
  shorter AH fee label; tighter Junk type grid.
- New: /dbox box delete <name>.

## 0.8.7
- Tax section: "Auction House posting fees paid from": Purse (default) /
  Everything, by % / Everything, by reverse %. With the last two, the
  posting fee is shared between the purse and every box (Deposit Box share
  = tax %, inside it by each box's %; reverse flips every %, 80 -> 20). A
  pot that can't pay passes the rest on; posting is only blocked if your
  total gold can't cover the fee. Part of profiles.

## 0.8.6
- Box goals use the gold / silver / copper entry (three boxes with coin
  icons, like "Only for income of at least"). All zeros = no goal. Saves
  as you type. The "When the goal is reached" column and buttons moved
  right to make room. (Replaces 0.8.5's typed goals.)

## 0.8.5
- Box goals can be any amount: type 50g, 5g 20s, 75s or 30c (a plain
  number still means gold). Goals show as "5g 20s 10c".

## 0.8.4
- DepositBox Junk - loot-window button has four clear looks:
  green ">"  = the item to destroy is worth less than the loot;
  gold "!"   = quest item, always made room for;
  red "!"    = green+ loot and nothing in your bags is cheaper;
  dimmed "!" = grey/white loot and nothing is cheaper.
  The tooltip headline says which, and how much more/less it's worth.
- Ctrl+click the button: pick the next item in line (cheapest first,
  wraps). Icons, colour and tooltip follow; nothing is destroyed until you
  click (Alt+click, or plain click if "Require Alt" is off).
- Income messages: the "wait while a vendor / mailbox / AH is open" hold
  can no longer get stuck (released after 2 minutes, and on zoning /
  reload). /dbox diag shows whether messages are being held.

## 0.8.3
- Deposit Box window: the From choice that takes from the whole Deposit Box
  is now labelled "All by %" so it fits the button; its tooltip explains it.

## 0.8.2 - DepositBox Junk is its own addon
- All destroy features moved into the optional addon "DepositBox Junk"
  (nested under DepositBox Remastered in the AddOn List). Untick it and
  none of it loads: no loot-window button, Alt+click on the icon just opens
  the window, no Junk section in options. Settings are kept.
- Shift+click on the loot-window button moves straight on to the next
  cheapest item (icon and tooltip update; "No more junk to destroy." when
  nothing is left). The button also refreshes when item info arrives.
- Runed Copper Rod added to the default "never delete" list. New defaults
  are added once to existing lists; anything you removed stays removed.

## 0.8.1 - profiles
- Profiles (shared by all characters), in a new Options section: pick a
  profile, Load it onto this character, Save as (new or overwrite), Copy
  to another profile, Delete, or Copy from character. Overwrite / load /
  delete need two clicks.
- A profile holds tax and exclusions, boxes (name, split, goal, overflow,
  order) and overflow end point, message settings, junk settings, window /
  icon look and start of week. Never gold, icon position, or the shared
  ignore list / protected types.
- Loading: boxes with the same name keep their gold; boxes not in the
  profile are removed (gold to Savings); new boxes start empty.

## 0.8.0 - destroy options
- The confirm popup is gone (the game wouldn't accept a destroy from it).
  "Require Alt to destroy (safety)": on = Alt+click the loot-window button
  to destroy + loot (plain click shows a hint); off = plain click does it.
  Your old setting carries over.
- Shift+click the loot-window button: never destroy that item.
- Alt+click the DepositBox icon destroys straight away (no swap from the
  icon for now - that's the loot-window button's job).
- "Destroy items up to": Poor (grey, default) / Common (white) /
  Uncommon (green). Above grey, items without vendor value and quest items
  are never touched; the game may show its own confirm box, which
  DepositBox leaves to you.
- "Never destroy these types" tick boxes (shared): recipes, trade goods
  (cloth, leather, ore & bars, herbs, cooking, elemental, enchanting, parts,
  jewelcrafting), consumables (food & drink, potions, elixirs, flasks,
  bandages, scrolls), reagents, keys, bags, ammo, gems. Names come from the
  game; categories this client doesn't have aren't shown. Defaults: recipes,
  cloth, leather, ore & bars, herbs, cooking, elemental, enchanting, food &
  drink, potions, elixirs, flasks, bandages.

## 0.7.10
- FIX: "Couldn't destroy ... it's back in your bags" for junk that was
  being destroyed fine: 0.7.9 checked the cursor before the server had
  confirmed the destroy and put the item back, cancelling it. Now it waits
  about a second before checking.
- Loot swap: the loot step waits until the junk's bag slot is actually
  empty, then loots (up to 2 seconds; otherwise it tells you to click it).

## 0.7.9 - destroy confirm window
- New confirmation window (when "Don't ask for confirmation" is off):
  [icon] item / "will be destroyed" / (to loot [icon] item) / OK, Cancel.
  Hover the icons for item tooltips. The loot-window button and Alt+click
  only open the window; OK runs exactly what auto mode does.
- Safety: if a destroy doesn't go through, the item is put straight back
  in its bag slot (never left on your cursor) and the loot step is skipped.
- /dbox diag shows a short trace of the last destroy attempts.

## 0.7.8 - help tooltips
- Hover help on dropdown choices: overflow types, overflow end point,
  income message styles, icon modes, floating style.
- Hover help on key controls: tax, exclusions, box split / goal, Add box,
  junk confirmation, ignore list, gate switches, and the window's
  From / To / Transfer.

## 0.7.7
- Expanded tooltip (Ctrl held, or the purse box) lists the boxes inside the
  Deposit Box - names and values only, Savings last.

## 0.7.6
- Floating style (Icon section): Icon or "Purse box" - a small
  tooltip-style box showing your purse live (same drag / lock / size /
  reset and clicks as the floating icon). Hovering it shows Purse and
  Deposit Box totals.
- Tooltip: hold Ctrl to also see the Deposit Box total (updates as you
  press / release Ctrl). The purse box always shows both.

## 0.7.5 - window layout
- Deposit Box window, with "Show percentages" on (default):
    40% Purse        : value
    60% Deposit Box  : value
       80% Mount     : value  (62%)  [5g]
       10% Savings   : value
  Grey percentages in front (Purse = what you keep, Deposit Box = tax,
  boxes = share of the tax); the goal % after a box is coloured red ->
  orange -> yellow -> yellow-green -> green "(full)"; [goal] in grey.
  Everything sits in aligned (invisible) columns. Goal bars removed.
  Hover a row for details.
- Option "Show percentages in the Deposit Box window" (Icon section);
  off = names and values only.

## 0.7.4
- Loot swap: when even your cheapest junk is worth more than the loot, the
  swap is still offered - the button turns red and the tooltip / confirm box
  show how much more the junk is worth. Click still swaps.

## 0.7.3
- Ignore list in options is a fixed 6-row area, alphabetical, with a
  scrollbar (and mouse wheel) when it holds more than 6 items.

## 0.7.2 - compact loot button, ignore list
- The loot-window "Make room" button is now icon-only: junk icon > loot
  icon. Hover for the details. Click swaps; Alt+click adds that junk to the
  ignore list instead.
- Ignore list (shared by all characters): items never deleted by the junk
  tools. Add/remove in options (drop an item on the box, shift-click it in,
  or type its name) or with /dbox destroy ignore|unignore [item],
  /dbox destroy list. Pre-filled with Hearthstone, Skinning Knife, Flint and
  Tinder, Mining Pick, Fishing Pole and Blacksmith Hammer.

## 0.7.1 - loot swap
- Looting with full bags: a "Make room" button appears on the loot window
  (and Alt + Left-click on the icon does the same while looting). One click
  deletes your cheapest junk stack and loots the most valuable item that
  didn't fit - only if the junk is worth less. Quest items always count as
  worth taking. Uses the same "Don't ask for confirmation" setting as the
  junk delete. If the game hasn't caught up, chat tells you to click the
  loot yourself.

## 0.7.0 - "Savings"
- With no boxes of your own, everything saved is simply the Deposit Box.
- Once you add a box, "Deposit Box" is the whole container (its total
  replaces the old "Total Savings" line) and the base pot is called
  "Savings", shown last under your boxes. It can't be moved or deleted and
  takes the share of the tax your boxes don't. Delete all your boxes and
  it's just the Deposit Box again. Saved data is unchanged.
- "Overflow Deposit" is now "Overflow Savings"; the overflow end point is
  Savings / Purse. Cascade overflow always runs down towards Savings.
- Same wording in the window, options, transfer / pay-from lists, stats,
  income messages and diagnostics.

## 0.6.3 - bank gold
- Depositing gold into the bank can only come from your Purse (new "bank"
  gate; guild bank deposits were already gated).
- Taking gold out of the bank or the guild bank goes to your Purse and is
  NOT taxed (labelled "bank" / "guild bank"; counted as untaxed income).
- Stats: new "Bank" row.

## 0.6.2
- Income messages wait while a vendor, mailbox or Auction House window is
  open and show one combined message when it closes ("+4g 12s vendor x14").

## 0.6.1
- Options page: each section (Tax, Boxes, When a purchase is blocked,
  Income messages, Junk, Stats, Icon, Gates) now sits in its own bordered
  panel with a title band; Gates has a red panel.
- "Only for income of at least" is now a gold / silver / copper entry
  (a minimum of 0 no longer shows as an empty box).
- Income message style "Off" renamed to "Blizzard default".

## 0.6.0 - Income messages, junk delete
- Income messages in chat showing where incoming gold went. Styles:
  Compact (purse | saved), Normal (default: Purse, Deposit Box total, each
  box, Savings), Verbose (adds tax rate, each box's share % and goal bars).
  Income within a few seconds is grouped ("loot x5"); minimum amount
  (default 10s); optional "hide the game's own loot-money line".
- Alt + Left-click the DepositBox icon (minimap, floating or Bagnon footer)
  deletes your cheapest junk stack - grey items only, judged by total
  vendor value, one per click. Confirmation box by default; option
  "Don't ask for confirmation".

## 0.5.0 - Stats window
- New Stats window (Stats button in the Deposit Box window, `/dbox stats`,
  or a keybinding): Session / Today / Week / Month / Total tabs.
- Source | Income | Spent table with Net, empty rows hidden: Loot, Quest
  rewards, Merchants, Repairs, Trainers, Flights, Auction House, AH refunds,
  Mail, Mail from your characters, Trade, Guild bank, Services, Other.
- Savings section: taxed into savings (per box and Deposit Box), overflow
  back to purse, untaxed income, moves between purse/savings/boxes, paid from
  boxes, gold saved from yourself (blocked purchases), unguarded losses.
- New income detection: loot, quest rewards, trade, guild bank withdrawals
  (earlier income stays under "Other"). Trade / guild bank / mail spending is
  labelled too.
- Session = since your last real login (a /reload doesn't reset it).
- Options: Start of week (default Monday), Reset stats (click twice;
  balances and boxes are never touched).
- `/dbox stats chat` still prints the old chat summary.

## 0.4.2
- New optional plugin **DepositBox Baganator** (`DepositBoxRemastered_Baganator`):
  Baganator's gold shows your Purse, alts show gold minus their savings.
  Loads only when Baganator + Syndicator are enabled; nests under
  DepositBox Remastered in the AddOn List like the Bagnon plugin.
- "Don't tax mail from my own characters" now understands Forever's
  "Name<separator>Surname" sender names.

## 0.4.1
- FIX: options panel failed to build ("attempt to index field 'char'"):
  Blizzard's dropdowns query their value as soon as they're created, which
  happens at addon load, before your character is loaded. All options
  getters/setters now cope with that.

## 0.4.0 - Stage 3: goals & overflow, block messages
- Box goals (in gold) with progress bars in the Deposit Box window; a box
  spent below its goal fills up again.
- Overflow per box once its goal is reached: Overflowing (keeps filling),
  Overflow Shared (split % among boxes that aren't full, Deposit Box
  included), Overflow Cascade (next box down the list that isn't full),
  Overflow Deposit (default), Overflow Purse (back to spendable gold).
- End point when nothing else can take overflow: Deposit Box (default) or Purse.
- Blocked purchases: chat message style Banner (default) / Single line / Off,
  with a coin icon; block sound Coin cancel (default) / Coin jingle /
  Lock clunk / Locked / Raid warning / None, with Preview.
- Options panel now scrolls; box rows have Split, Goal and "When the goal is
  reached" columns.
- Save data schema 4; existing boxes get no goal and Overflow Deposit.

## 0.3.1 - icon options (per character)
- Icon: Minimap / Floating / Hidden (options panel or `/dbox icon ...`).
- Floating icon: drag anywhere with the left mouse button, size 50%-200%
  (keeps its centre when resized), lock, reset position.
- Tooltip direction: Automatic (opens toward the middle of the screen) or
  one of 8 directions. Also applies where an info bar / Bagnon's footer
  lets the addon place its own tooltip.
- All icon settings are per character; each character starts from the old
  shared minimap position.
- `/dbox minimap` still works (switches between Minimap and Hidden).

## 0.3.0 - Stage 2: boxes
- Named boxes: each takes its % of the tax; the Deposit Box takes the rest
  (including rounding). Add / rename / reorder / delete in the options panel;
  deleting a box moves its gold to the Deposit Box.
- New Deposit Box window: Purse, Deposit Box, every box, Total Savings,
  Total Gold, plus Transfer (From / To / amount) between Purse, Deposit Box
  and any box. "All savings (by split)" withdraws from everything by the
  tax split, spreading any shortfall.
- Pay from a box: choose it in the window (or `/dbox pay <box>`); purchases
  come out of that box first, then your purse. Resets when you close the
  vendor, trainer, mailbox, trade, Auction House, guild bank or flight map.
- Options panel (Esc > Options > AddOns, right-click the minimap icon,
  `/dbox options`): tax, tax exclusions, boxes, minimap icon, gate switches.
- Optional tax exclusions, both OFF by default: mail from your own
  characters, Auction House outbid refunds. AH sales are always taxed.
- Wording: "Purse" (spendable gold), "Total Savings", "Total Gold".
- Minimap / Bagnon footer: hover shows only your Purse; left-click opens the
  window; right-click opens options. The feed text shows Total Savings.
- Save data schema 3 (boxes); your Deposit Box balance carries over.
- Plugin API 2: Bagnon alts show gold minus their Total Savings.

## 0.2.1
- FIX: opening the bank showed "DepositBoxRemastered has been blocked from an
  action only available to the Blizzard UI". Blizzard's bank window unlocks the
  free first bank tab automatically, using a Blizzard-only function that 0.2.0
  had wrapped. The wrap is removed; the free tab unlocks on your next bank visit.
- Buying bank tabs is now listed as not guarded.

## 0.2.0 - all gates
Only GOLD is ever gated. Other currencies are never read or blocked; items
that cost gold AND another currency are gated on the gold part only.
- Trainers (class, profession, riding).
- Flight paths.
- Mail: postage, gold attached to mail (including gold dragged from the bag
  display), paying C.O.D.
- Trade window: the Trade button stays disabled while the gold you offer is
  more than your bag can cover.
- Guild bank: gold deposits, buying tabs.
- Auction House: bids, buyouts, commodity purchases, listing deposits.
- NPC services: gossip options that cost gold, talent respec, quests that
  require gold, bank bag slots, bank tabs, stable slots, barber.
- `/dbox status` shows "partial" when a gate skipped something this client
  doesn't have; `/dbox stats` lists spending per gate.
- Still not guarded: transmogrification costs.

## 0.1.1
- Minimap icon: left-click opens the Deposit Box, right-click lists commands,
  hover shows Deposit Box / bag / total and today's stats. `/dbox minimap` hides/shows it.
- Databroker feed "DepositBox Remastered" (shows in Bagnon's footer carousel,
  ElvUI, Titan Panel, etc.).
- New optional plugin addon **DepositBox Bagnon** (`DepositBoxRemastered_Bagnon`):
  Bagnon's bag gold shows spendable gold, including for alts DepositBox knows.
- AddOn list: listed under "Bags & Inventory"; the Bagnon plugin nests underneath.
- FIX: character keys are now Forever-aware ("Name Surname-Ruleset"). 0.1.0 used
  name + realm, which could merge two characters with the same first name.
  Existing data is moved automatically on login (save data schema 2).
- Safer bag gold display: no longer runs Blizzard's money code from addon code
  (avoids tainting Blizzard frames); only the coin text is rewritten.
- Public plugin API (`DepositBoxRemastered.API`); plugins show in `/dbox status`.
- Embedded libraries: LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0.

## 0.1.0 - Stage 1
- Gold tracking: a set % of all income is taxed into the Deposit Box.
- Bag and merchant money displays show only spendable gold.
- Gates: merchant purchases (all click/drag/stack/confirm paths), buybacks,
  Repair All (guild-bank repairs not gated), single-item repair cursor.
- Unknown prices fail closed (blocked) so a patch can't silently leak gold.
- Deposit Box window: balances, tax rate, deposit / withdraw.
- Gold changes while the addon wasn't watching are detected on login and not taxed.
- Stats recorded from day one (`/dbox stats`); blocked purchases counted.
- `/dbox status` and `/dbox diag` for patch-day checks.
- Versioned save data (schema 1), account-wide, keyed by character.
- Keybinding: open / close Deposit Box.
- Built against Blizzard UI source, Forever 1.60.1 (70755).
