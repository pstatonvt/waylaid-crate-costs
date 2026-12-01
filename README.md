![Waylaid Crate Costs](assets/banner.png)

# Waylaid Crate Costs

Hover a Waylaid Crate and the tooltip shows the cheapest way to fill it, using
the auction house prices [Auctionator](https://www.curseforge.com/wow/addons/auctionator)
has already scanned, minus the materials you already have.

```
Waylaid Crate Costs                     scan 3 h ago
Cheapest: 20 Silverleaf                 3s 40c
   10 Briarthorn                        5s
   10 Earthroot  (have 4)               6s
Hold Shift for all 5 bundles
```

Made for the Forever client (game version 1.60.1).

## How crates work

Each Waylaid Crate (Merchant's Favor) is filled with **one** of its bundles: a single
material at a fixed amount, such as 20 Peacebloom *or* 20 Silverleaf *or* 10 Earthroot.
Waylaid Crate Costs prices every bundle as *(amount − what you own) × Auctionator's
lowest buyout* and puts the cheapest first. A bundle you already have in full shows
**Ready**.

## Features

- Cost section on every typed crate's tooltip (all 32: Apprentice to Artisan; herbs,
  ore, textiles, curiosities, fabrics, ingots, parts)
- Hold **Shift** for every bundle with its unit price
- Counts your bags and bank (and the warband bank, where the client has one)
- Warns when a price is old, like `(3d)`, and when Auctionator's last scan saw fewer
  than you need, like `(only 8 seen)`
- Sealed crates say where to turn them in (your faction's Inventory Intake) and how
  much Favor they're worth, where known
- **Crates window**: every crate you carry with its cheapest bundle and the total. Owned
  materials are shared out, so two crates never count the same stack twice
- **Shopping list** button: makes an Auctionator shopping list called "Waylaid Crates"
  with exactly what to buy
- Minimap button (works with button collectors such as Keyring), options window and a
  page under Esc > Options > AddOns
- Nothing added in combat unless you turn it on

## Usage

| Command | What it does |
|---|---|
| `/wcc` | open or close the crates window |
| `/wcc options` | options window |
| `/wcc list` | print the cheapest bundle for each crate in your bags |
| `/wcc shop` | make the Auctionator shopping list |
| `/wcc status` | what the addon can see on this client |
| `/wcc dump [itemID]` | print every tooltip line of a crate (for bug reports) |
| `/wcc minimap` | show or hide the minimap button |
| `/wcc reset` | reset window positions |

`/waylaidcratecosts` works too. Minimap button: left-click for the crates window,
right-click for options, drag to move.

## Installation

Unzip into `World of Warcraft\_forever_\Interface\AddOns\` so you have
`AddOns\WaylaidCrateCosts\WaylaidCrateCosts.toc`, then restart the game. Install
Auctionator and run a full scan at the auction house to get prices.

## License

MIT

## Support

Enjoying it? [Buy me a coffee](https://buymeacoffee.com/pstaton)
