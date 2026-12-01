# Changelog

## 2.1.0 - 2026-12-01

First public release.

Tracking:

- Notes every change in your gold and puts it under a source: Auction sales, Auction purchases, Auction fees, Vendors, Repairs, Loot, Quests, Crafting orders, Trades, Mail, Flight paths, Trainers, Barber, Transmog, Guild bank, Black Market, Other services, While logged out or Not identified.
- Uses the exact amount when the game gives one first (auction sale mails, auction deposits and purchases, quest rewards, vendors, repairs, the guild and Warband banks, sending mail, COD, crafting orders), and otherwise the window you have open.
- Auction sale mails are split into the sale and the deposit you get back.
- Keeps the names of the items, quests and players behind each source.
- Gold moved between your own characters by mail, trade or the Warband bank is listed under Between your characters and not counted as gained or spent.

Window:

- Pick a period (Today, Last 7 days, Last 30 days, All time) and all characters or one.
- Cards for Gained, Spent, Net, Gold now (all characters plus the Warband bank) and This session.
- Tabs: By source (click a source to see what is behind it), By item, By character, By day and Recent changes.
- Click a column title to sort. Window Scale slider. Esc closes the window.
- Right-click a character in By character to forget it.

Minimap and commands:

- Minimap button: click to open, drag to move, point at it for a summary. The addons menu by the minimap and Options > AddOns open the window too.
- `/ql` opens the window. `/ql today`, `week`, `month` and `all` print your totals. `/ql minimap`, `/ql reset`, `/ql errors`, `/ql debug`.

Saved data:

- Day-by-day totals for the last 90 days; older days are folded into monthly totals. The last 3000 single gold changes.
- A small diagnostic log for bug reports, with problems and one line per login and logout.
- Saved data from a newer version of the addon is never overwritten: tracking turns off until you update.
