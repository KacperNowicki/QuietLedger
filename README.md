# Quiet Ledger

<p align="center">
  <img src="assets/quiet-ledger-logo.svg" alt="Quiet Ledger logo" width="180">
</p>

Quiet Ledger is a World of Warcraft addon for Retail. It shows where your gold comes from and where it goes, across all your characters. It notes every change in your gold, works out what it was (an auction sale, a repair, a quest reward and so on) and adds it up by day, source, item and character.

## Open it

Type `/ql`, click the minimap button, or pick Quiet Ledger in the addons menu by the minimap. **Options > AddOns > Quiet Ledger** has a button that opens it too.

Drag the top of the window to move it. Esc closes it. The window remembers where it was, the period, the character and the tab you last looked at.

## The window

At the top left you pick a period: **Today**, **Last 7 days**, **Last 30 days** or **All time**. At the top right you pick **All characters** or one character. The character list shows each character's gold, richest first.

The cards under them show:

- **Gained**, **Spent** and **Net** (gained minus spent) for the period. Under Gained and Spent is the biggest source, for example "mostly auction sales".
- **Gold now**: the gold of every character as of the last time you played it, plus your Warband bank. With one character picked, just that character.
- **This session**: what you gained minus what you spent since you logged in or reloaded, on the character you are playing. After 10 minutes it also shows gold per hour.

Point at a card for details. Below the cards are five tabs.

### By source

One row per source, with **Times** (how many gold changes), **Gained**, **Spent** and **Net**. The sources are Auction sales, Auction purchases, Auction fees, Vendors, Repairs, Loot, Quests, Crafting orders, Trades, Mail, Flight paths, Trainers, Barber, Transmog, Guild bank, Black Market, Other services, While logged out and Not identified. Only sources with something in the period are listed.

**Between your characters** is listed at the bottom, marked "not counted". It holds gold moved between your own characters and is never added to Gained or Spent.

Click a source with an arrow to see what is behind it: the items, quests or players, with how many you sold or bought. **All sources** takes you back. Sources the game gives no names for, like Loot and Repairs, have no arrow.

### By item

Everything you bought and sold at the auction house and at vendors, one row per item: **Sold**, **Gained**, **Bought**, **Spent**, **Auction fees** and **Net**. Sales are counted after the auction house cut.

### By character

Your Warband bank and each character: **Gold now**, **Gained**, **Spent**, **Net** and **Last played**. Click a character to show only that character in the cards and the other tabs. Click it again to show all of them.

Right-click a character to forget it, for example one you deleted or moved to another account. Its gold stops counting in your total; what it gained and spent in the past still counts in your totals. If you play it again, it comes back by itself. You can't forget the character you are playing.

### By day

A bar for each day: gains go up in green, spending goes down in red, both on the same scale. Point at a day to see what you gained and spent that day and all your gold at the end of that day. The line at the bottom of the window names your best and worst day. **All time** shows up to the last 90 days.

### Recent changes

Every single gold change in the period, newest first: when, which character, the source, what it was and the amount.

### Sorting and size

Click a column title to sort by it. Click it again to reverse the order.

**Window Scale** at the top resizes the window from 75% to 150%. The window keeps the same size whatever your game's UI scale is, and shrinks if it would not fit on the screen. `/ql reset` puts it back in the middle at its normal size.

## Minimap button

Click it to open the window. Drag it to move it around the minimap. Point at it for a summary: today's net with what you gained and spent, the last 7 days, this session (with gold per hour after 10 minutes) and all your gold. The Quiet Ledger line in the addons menu by the minimap shows the same summary.

Hide the button with `/ql minimap` or the switch in **Options > AddOns > Quiet Ledger**.

## How it knows what a gold change was

Every time your gold changes, Quiet Ledger takes the difference and works out where it came from:

1. **Known prices first.** Many actions tell the addon the amount before the gold moves: collecting an auction sale from the mailbox (split into the sale and the deposit you get back), posting an auction (the deposit), cancelling one, buying or bidding at the auction house, a quest reward, buying from a vendor, selling to a vendor, buying back, repairing everything, depositing or taking gold at the guild bank or the Warband bank, sending gold or paying postage, paying COD, and filling a crafting order. A gold change that matches is booked to it, with the item, quest or player name.
2. **Otherwise, what you have open.** The change goes to the window you have open or just closed: a vendor, the auction house, the mailbox, a flight master, a trainer, the barber, the transmogrifier, the guild bank, the bank, the Black Market, crafting orders, a loot window, a quest window or a trade. Other service NPCs, like a stable master, go under Other services with the NPC's name. Single-item repairs are found from the repair bill going down. The Sell All Junk button is listed as "Junk". Gold from finishing a Dungeon Finder run goes under Quests as "Dungeon Finder reward".
3. **Anything else** goes under Not identified. This should be rare.

Gold you move between your own characters by mail, by trade or through the Warband bank is listed under Between your characters, but not counted as gained or spent.

Nothing is scanned on a timer and your bags are never scanned.

## What it keeps

- Totals per day, per character and per source, with the names of the items, quests and players behind them.
- Day by day for the last 90 days. Older days are folded into one total per month. They still count in All time and in every tab; only the By day chart stops at 90 days.
- The total of all your gold at the end of each day, for the By day chart.
- The last 3000 single gold changes, for Recent changes.
- A small diagnostic log for bug reports (see below).

Everything stays in your own SavedVariables file. Quiet Ledger sends nothing anywhere: no chat messages, no addon messages.

If your saved data comes from a newer version of Quiet Ledger, it is left exactly as it is. Tracking turns off and a chat message asks you to update the addon.

## Known limits

- It starts counting when you install it, and only on characters you log in on with it turned on. A character's gold shows up after you log in on it once.
- Gold that changes while the addon is not running (on another PC, or with the addon turned off) shows up as **While logged out** the next time you log in on that character.
- Gold sent to one of your characters counts as Between your characters only once Quiet Ledger knows that character, that is, after you have logged in on it with the addon.
- Auction sale mails only give the item name, so the quality ranks of one item are added together under one name.
- A trade where gold goes both ways is one entry with the difference.
- Retail only.

## Install

1. Put the `QuietLedger` folder in your game's `_retail_/Interface/AddOns` folder.
2. Restart the game or run `/reload`.
3. Type `/ql`.

## Commands

```text
/ql                   open or close the window
/ql today             print today's gained, spent and net for all characters
/ql week              the same for the last 7 days
/ql month             the same for the last 30 days
/ql all               the same for all time
/ql minimap           show or hide the minimap button
/ql reset             put the window back in the middle at its normal size
/ql errors            errors the addon caught, for a bug report
/ql debug             the last lines of the diagnostic log
/ql help              list the commands
```

`/quietledger` works the same as `/ql`.

## Reporting a problem

Report problems at [github.com/KacperNowicki/QuietLedger](https://github.com/KacperNowicki/QuietLedger). Please include what these print:

- `/ql errors`: errors the addon caught in this version, where they happened and how often.
- `/ql debug`: how many lines of each kind the diagnostic log holds, and the last few lines.

The diagnostic log is kept in your SavedVariables file as `QuietLedgerDebug`. It keeps about the last 600 lines. It only holds problems (errors, gold changes it could not place, payments it expected that never came, and gold that changed while you were logged out) plus one line per login and logout. Each line names the character it happened on.

## License

[CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/): you can share and change it, but not sell it, and forks keep the same license. Donations and CurseForge rewards for free forks are fine. The bundled fonts (Inter and Cinzel) keep their own SIL Open Font License; see `QuietLedger/Media/Fonts/licenses`. Details in [LICENSE](LICENSE).
