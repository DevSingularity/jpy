# jpy design language

The notch is hardware. jpy should look like the hardware got bigger, not like a window opened under it.

## Principles

1. **Ink first.** The island is pure black, with no border, gradient, glow or shadow. It has to vanish into the camera housing.
2. **One signal per activity.** Each activity owns one flat colour from `Theme`. Use it for live state and data, never as decoration. Everything else is white at three strengths.
3. **Concentric corners.** Panel radius 34, margin 14, tile radius 20. Anything nested deeper keeps subtracting.
4. **One big fact.** Each half tile has a single hero value readable in under a second. Support it with at most two quieter groups.
5. **Closed is still useful.** The closed island shows a number, not a logo. A second running activity becomes a detached bubble.
6. **Elastic open, calm close.** Opening uses `Theme.open`, closing uses `Theme.close`. Content only fades. Reduce Motion replaces both with a fade.

## Type

SF Pro Rounded with tabular digits, through the `Font.island…` styles: hero 38, value 22, title 13, body 12, caption 11. Nothing smaller than 11 except the battery ring and page tabs. Sentence case.

## Space

A half tile is 301 x 156 and a full one is 612 x 156. Tile padding is 14, gaps are multiples of 2. Nothing scrolls sideways, because sideways swipes change pages.

## States

Every activity handles: ready, loading, empty, permission needed, and failed. The last four use `Notice`, say what happened, and offer the next step. Never show invented numbers for missing data.

## Signature pieces

- **Timer:** a straight tape measure you drag, with a fixed centre needle.
- **Calendar:** a week strip above the next events, with a line for now.
- **Weather:** one temperature and a range line for the coming hours.
- **System:** one hero reading per resource, with a plain area graph and the top three apps.
- **Agents:** remaining limit as the hero, with daily bars.
- **Shelf:** real thumbnails in a row, on the tile.
- **Mirror:** the picture fills the tile.

## Mark

A lowercase j whose dot is the notch. Black on orange `FF6B2C` for the icon, single colour everywhere else.
