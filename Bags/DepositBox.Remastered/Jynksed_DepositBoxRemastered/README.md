# DepositBox Remastered

A WoW Forever addon. A share of every gold you earn goes into your savings: a **Deposit Box** plus
any named boxes you make. Your **Purse** is what's left, and every gold
spend in the game can only use the Purse.
Inspired by the original DepositBox addon.

## Install

Copy the `DepositBoxRemastered` folder into your Forever install:

    World of Warcraft\<forever folder>\Interface\AddOns\DepositBoxRemastered\

The `.toc` file must sit directly inside that folder.

Optional bag-addon plugins (copy them next to it; each only loads when its
bag addon is enabled, so it's fine to install both):
- `DepositBoxRemastered_Bagnon` - Bagnon's gold shows your Purse
- `DepositBoxRemastered_Baganator` - Baganator's gold shows your Purse
They appear under DepositBox Remastered in the AddOn List and can be unticked.

## Commands

| Command | What it does |
|---|---|
| `/dbox` | Open / close the Deposit Box window |
| `/dbox options` | Options panel (also Esc > Options > AddOns) |
| `/dbox pay <box\|deposit\|purse>` | Pay from a box until the shop window closes |
| `/dbox tax <0-100>` | Set the tax on income (default 10%) |
| `/dbox stats` | Open the Stats window (`/dbox stats chat` for a chat summary) |
| `/dbox icon <minimap\|floating\|hidden>` | Where the icon lives (per character) |
| `/dbox icon lock\|unlock\|reset` | Floating icon: lock, unlock, move to screen centre |
| `/dbox status` | Which gates are working |
| `/dbox diag` | Copyable report for bug reports and updates |
| `/dbox gate <name> <on\|off>` | Emergency switch if a patch breaks a gate (`/dbox help` lists names) |

A keybinding for opening the box is under Options > Keybindings > AddOns.

## Icon clicks

- Left-click: Deposit Box window. Right-click: options.
- Alt + Left-click: delete your cheapest junk (grey) stack.

## Coverage (0.2.0)

Guarded: merchant, buyback, repairs, trainers, flights, mail (postage, sending
gold, C.O.D.), trade, guild bank, Auction House, NPC services (gossip costs,
respec, gold quests, bank bag/stable slots, barber).
Not guarded: transmogrification, buying bank tabs. Only gold is gated, never other currencies.

## After a WoW patch

1. Run `/dbox status`.
2. All OK? Usually only the `## Interface:` number in the `.toc` needs bumping
   (get it with `/dump GetBuildInfo()`, 4th value).
3. Something disabled? Run `/dbox diag` and paste the report.

## Tests

The money maths (`Core/Ledger.lua`) is pure Lua and has offline tests:

    lua5.1 tests/test_ledger.lua
