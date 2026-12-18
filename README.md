# Polish station boards for Minecraft (roleplay project)

Small scripts that turn Polish rail timetable data into tiny JSON files, which an
in-game computer reads to drive a departure/arrival board (Create + CC:Tweaked).

**This is a hobby / roleplay project. It is not an official PKP, PKP PLK or
operator product. Times are scheduled times only and are indicative; do not use
them for real travel.**

## Data sources and attribution

The files in `data/` are derived from the GTFS feed "Polish Trains":

- Schedule data: **PKP Polskie Linie Kolejowe S.A.** (https://www.plk-sa.pl/klienci-i-kontrahenci/api-otwarte-dane)
  and **Koleje Mazowieckie – KM sp. z o.o.**
- GTFS feed: **Mikołaj Kuranowski** (https://mkuran.pl/gtfs/)
- Reuse terms: https://bip.plk-sa.pl/ponowne-wykorzystywanie and
  https://bip.mazowieckie.com.pl/pl/ponowne-wykorzystywanie-informacji-sektora-publicznego

The source data was downloaded automatically on the dates and times recorded in
the `generated` and `feed_version` fields of each JSON file. The data has been
processed (filtered to two stations, converted to JSON, and station and train
names transliterated to plain ASCII). The original data providers are not
responsible for this processing or for how it is presented here.

The feed is provided "as is" without warranty of any kind.

## License

The code in this repository (`build.py`, the Lua scripts in `lua/`, the workflow file) is
released under the MIT License (see `LICENSE`). This license does **not**
cover the timetable data in `data/`, which remains subject to the terms linked
above.
