# In-game setup (Create ACC + Display Link)

Timetable data is rebuilt by GitHub Actions into `data/*.json`; the board reads it
over HTTP with two ACC Lua nodes. Times are **scheduled** times (roleplay only).

## 1. Scripts

Create two ACC Lua functions and paste the files from `lua/`:

| ACC script   | File                  | Runs         | Purpose                               |
|--------------|-----------------------|--------------|---------------------------------------|
| `fetch_acc`  | `lua/fetch_acc.lua`   | rarely       | downloads the station JSON            |
| `format_acc` | `lua/format_acc.lua`  | every 1-2 s  | builds the board lines, flips pages   |

Graph: `fetch_acc.result` -> `format_acc.value` -> `Display Link Output.Lines`.
`format_acc` accepts either an input named `doc` or `value`.

## 2. Settings to edit

`fetch_acc.lua`
- `STATION` - `"rzeszow_glowny"` or `"przemysl_glowny"` (one board per station)
- `BASE` - already points at this repo's `data/` folder
- `KEEP` - rows kept per page

`format_acc.lua`
- `WIDTH` - characters per line of YOUR display board (default 40)
- `ROWS` - timetable rows shown below the title (default 6)
- `PAGE_S` - seconds before flipping departures <-> arrivals (default 10)
- `SHOW_TRACK` - `true` shows platform/track like `2/1`; needs a wider board
  (the destination column shrinks to ~8 characters at WIDTH 40)

## 3. Run fetch rarely

The fetch node does an HTTP request each time it runs. Trigger it from a slow
timer / interval node, not every tick (every 1-5 minutes is plenty; the file only
changes twice a day). The format node can run as often as you like - it only does
maths on the stored text.

## 4. Reading the board

```
ODJAZDY Rzeszow Glowny
04:12 REG 39430   Tarnow       3  3h29
```
columns: scheduled time, train, destination (or origin on the arrivals page),
platform, time until departure (`TERAZ` = now).

Error text: `ERR:download` = HTTP failed (check the URL / CC http rules),
`ERR:bad data` = file is not the expected JSON, `Brak danych / czekam...` = format
node has not received any text yet.
