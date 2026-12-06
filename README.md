# CowCraft

A profession helper for **WoW: Forever**. It levels your professions for you, keeps track of the mats on all your characters, and tells you what to craft, keep and sell. Type `/cc` in game.

## Install (the easy way)

1. Download **[CowCraftUpdater.exe](https://github.com/Yodamoo/CowCraft/releases/latest/download/CowCraftUpdater.exe)** (this link always gives the newest one).
2. Run it. A small CowCraft window opens, finds your WoW: Forever folder, and shows the installed and newest version. Click **Install** (or **Update**).
   - If it can't find WoW, click **Change…** and pick your **World of Warcraft** folder. It remembers it.
   - Windows may say "Windows protected your PC" because the program isn't signed. Click **More info**, then **Run anyway**. You only see this the first time.
3. Start WoW (or type `/reload` if it's already running) and type `/cc`.

The updater only ever changes the `Interface\AddOns\CowCraft` folder. It never touches your settings or other add-ons.

### Keep it updated by itself (optional)

At the bottom of the updater window:

- **Keep running in the system tray**: closing the window leaves a little cow icon in the tray, and it checks for a new CowCraft every 6 hours. Click the cow to open it, right-click it to quit.
- **Install updates automatically**: installs new versions by itself and pops up a note. Without it, it just tells you an update is out.
- **Start with Windows**: starts in the tray when you log in. Untick it to turn it off again (it uses your normal Windows startup list, no admin rights needed).

The updater also updates itself when a new version comes out.

**Manual install:** download `CowCraft-x.y.z.zip` from Releases and unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so that you end up with `AddOns\CowCraft\CowCraft.toc`.

## First time in game

Log in each character once, open their bank once, and open each profession window once, so CowCraft can see your skills, recipes and mats. The window opens with a **How to use** page that explains everything.

## What it does

- **Overview**: every character's professions, skill and what to do next.
- **Leveling guide**: the step you're on, the mats it needs (counted across all characters), recipes to get and where, and a shopping list to 300.
- **Mats to keep**: what your characters still need for leveling, so you don't sell it by mistake.
- **Sell / AH**: spare mats, sorted into craft-into-something-worth-more, sell, hold for a recipe, or vendor.
- **Crafting panel** next to the profession window: one-click crafts for skill-ups and gold.
- **Bank panel**: deposit spare mats, withdraw what you need now.
- **Vendor button**: buys vials, spices, thread and so on, never more than your other mats can use.
- **Auction house panel**: price scan for your professions only, buy missing mats, post your sell list (one click per buy or post, as Blizzard requires). Learns what actually sells for you from your auction mail.
- Works on its own. **TradeSkillMaster** and **Auctionator** are used as extra price sources if you have them.

## Commands

`/cc` opens the window. `/cc help`, `/cc guide`, `/cc mats`, `/cc sell` open a tab.
`/cc filter on|off`, `/cc hold [item] 40`, `/cc unhold [item]`, `/cc cap 150`, `/cc floor 70`, `/cc duration 24`, `/cc scanage 60`, `/cc transmute`, `/cc tooltip`.

## Credits and data

- Leveling routes: [Wowhead](https://www.wowhead.com/forever) WoW: Forever "Tried & Tested" profession leveling guides and profession overviews.
- Rank level requirements: [Icy Veins](https://www.icy-veins.com/).
- Recipe sources, vendors, and where materials drop: [Wowhead](https://www.wowhead.com/forever) and [QuestieDB](https://github.com/Questie/Questie) WoW: Forever data.
- No paid guide content is included.

Made by the Cow Tippers guild.
