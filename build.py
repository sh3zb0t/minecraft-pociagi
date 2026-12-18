#!/usr/bin/env python3
"""Build tiny per-station JSON timetables from the "Polish Trains" GTFS feed.

Output (data/<slug>.json), the schema the in-game Lua scripts expect:

    {
      "station": "Rzeszow Glowny",
      "generated": "2026-12-19T02:30:00Z",
      "feed_version": "...",
      "dep": [ {ts, time, train, dest, plat, track}, ... ],
      "arr": [ {ts, time, train, from, plat, track}, ... ]
    }

ts   = UTC epoch seconds (what os.epoch("utc")/1000 gives in-game)
time = local Europe/Warsaw "HH:MM"

Standard library only. Usage:
    python build.py                       # download feed, write data/*.json
    python build.py --zip feed.zip        # use a local feed file
    python build.py --inspect             # print sample rows + column info
"""
import argparse
import csv
import io
import json
import sys
import time
import unicodedata
import urllib.request
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

FEED_URL = "https://mkuran.pl/gtfs/polish_trains.zip"
TZ = ZoneInfo("Europe/Warsaw")

# slug -> station name as it appears in stops.txt (matched after ASCII folding).
STATIONS = {
    "rzeszow_glowny": "Rzeszow Glowny",
    "przemysl_glowny": "Przemysl Glowny",
}

WINDOW_PAST_H = 3     # keep trains that left up to 3 h ago
WINDOW_FUTURE_H = 48  # board must stay populated until the next build
OUT_DIR = Path(__file__).parent / "data"

_EXTRA = {"ł": "l", "Ł": "L", "đ": "d", "Đ": "D"}

# Ukrainian/Russian Cyrillic (international trains from Przemysl run to Kyiv etc.)
_CYR = {
    "а": "a", "б": "b", "в": "v", "г": "h", "ґ": "g", "д": "d", "е": "e", "є": "ye",
    "ж": "zh", "з": "z", "и": "y", "і": "i", "ї": "yi", "й": "y", "к": "k", "л": "l",
    "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u",
    "ф": "f", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "shch", "ь": "",
    "ъ": "", "ы": "y", "э": "e", "ю": "yu", "я": "ya", "ё": "yo", "'": "", "’": "",
}
_TRANSLIT = str.maketrans(
    {**_EXTRA, **_CYR, **{k.upper(): v.capitalize() for k, v in _CYR.items() if v}})


def ascii_fold(s: str) -> str:
    """'Rzeszów Główny' -> 'Rzeszow Glowny'; Cyrillic is transliterated.
    The Lua side slices bytes, so the output must be pure ASCII."""
    s = (s or "").translate(_TRANSLIT)
    s = unicodedata.normalize("NFKD", s)
    s = "".join(c for c in s if not unicodedata.combining(c))
    return "".join(c if ord(c) < 128 else "?" for c in s).strip()


def download(url: str) -> bytes:
    last = None
    for attempt in range(4):
        try:
            req = urllib.request.Request(
                url, headers={"User-Agent": "minecraft-pociagi/1.0 (hobby project)"})
            with urllib.request.urlopen(req, timeout=120) as r:
                return r.read()
        except Exception as e:  # noqa: BLE001
            last = e
            print(f"download attempt {attempt + 1} failed: {e}", file=sys.stderr)
            time.sleep(5 * (attempt + 1))
    raise SystemExit(f"could not download {url}: {last}")


def read_csv(zf: zipfile.ZipFile, name: str):
    """Yield dict rows; yields nothing if the file is absent (calendar.txt is optional)."""
    if name not in zf.namelist():
        return
    with zf.open(name) as f:
        yield from csv.DictReader(io.TextIOWrapper(f, encoding="utf-8-sig", newline=""))


def parse_gtfs_time(s: str) -> int:
    h, m, sec = (int(x) for x in s.split(":"))
    return h * 3600 + m * 60 + sec


def service_instant(day, secs: int) -> datetime:
    """GTFS rule: seconds are counted from 'noon minus 12h' on the service day."""
    noon = datetime(day.year, day.month, day.day, 12, tzinfo=TZ)
    return noon - timedelta(hours=12) + timedelta(seconds=secs)


def active_services(zf, days):
    """service_id -> set of dates (from `days`) on which it runs."""
    names = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    active = {}
    for r in read_csv(zf, "calendar.txt"):
        start = datetime.strptime(r["start_date"], "%Y%m%d").date()
        end = datetime.strptime(r["end_date"], "%Y%m%d").date()
        for d in days:
            if start <= d <= end and r[names[d.weekday()]] == "1":
                active.setdefault(r["service_id"], set()).add(d)
    for r in read_csv(zf, "calendar_dates.txt"):
        d = datetime.strptime(r["date"], "%Y%m%d").date()
        if d not in days:
            continue
        if r["exception_type"] == "1":
            active.setdefault(r["service_id"], set()).add(d)
        elif r["exception_type"] == "2":
            active.get(r["service_id"], set()).discard(d)
    return active


def find_station_stops(zf):
    """slug -> set of stop_ids (the station itself plus child platforms/stops)."""
    stops = {r["stop_id"]: r for r in read_csv(zf, "stops.txt")}
    wanted = {ascii_fold(v).lower(): slug for slug, v in STATIONS.items()}
    result = {slug: set() for slug in STATIONS}
    for sid, r in stops.items():
        slug = wanted.get(ascii_fold(r["stop_name"]).lower())
        if slug:
            result[slug].add(sid)
    for sid, r in stops.items():  # children whose parent is one of ours
        for slug, ids in result.items():
            if r.get("parent_station") and r["parent_station"] in ids:
                ids.add(sid)
    for slug, ids in result.items():
        if not ids:
            raise SystemExit(f"station '{STATIONS[slug]}' not found in stops.txt")
    return stops, result


def train_label(trip, route):
    """'IC 38112/3 Szkuner' style label. Field usage differs per feed, so be tolerant."""
    cat = (route.get("route_short_name") or "").strip()
    num = (trip.get("trip_short_name") or "").strip()
    name = (trip.get("trip_headsign") or "").strip() if not num else ""
    long_name = (route.get("route_long_name") or "").strip()
    parts = [p for p in (cat, num or name) if p]
    label = " ".join(parts) or trip["trip_id"]
    if long_name and long_name != cat and num:
        label += " " + long_name
    return ascii_fold(label)


def build(zf, inspect=False):
    now = datetime.now(timezone.utc)
    lo = now - timedelta(hours=WINDOW_PAST_H)
    hi = now + timedelta(hours=WINDOW_FUTURE_H)

    today = now.astimezone(TZ).date()
    days = {today + timedelta(days=i) for i in range(-1, 4)}
    services = active_services(zf, days)

    stops, st_ids = find_station_stops(zf)
    all_ids = {i for ids in st_ids.values() for i in ids}
    id2slug = {i: s for s, ids in st_ids.items() for i in ids}

    trips = {r["trip_id"]: r for r in read_csv(zf, "trips.txt")}
    routes = {r["route_id"]: r for r in read_csv(zf, "routes.txt")}

    # single pass over stop_times: first/last stop of each trip + rows at our stations
    first, last, hits = {}, {}, []
    cols = None
    for r in read_csv(zf, "stop_times.txt"):
        cols = cols or list(r.keys())
        tid, seq = r["trip_id"], int(r["stop_sequence"])
        if tid not in first or seq < first[tid][0]:
            first[tid] = (seq, r["stop_id"])
        if tid not in last or seq > last[tid][0]:
            last[tid] = (seq, r["stop_id"])
        if r["stop_id"] in all_ids:
            hits.append(r)

    def stop_name(sid):
        return ascii_fold(stops[sid]["stop_name"]) if sid in stops else "?"

    out = {slug: {"dep": [], "arr": []} for slug in STATIONS}
    for r in hits:
        trip = trips.get(r["trip_id"])
        if not trip:
            continue
        slug = id2slug[r["stop_id"]]
        seq = int(r["stop_sequence"])
        is_first = seq == first[r["trip_id"]][0]
        is_last = seq == last[r["trip_id"]][0]
        route = routes.get(trip["route_id"], {})
        stop = stops[r["stop_id"]]
        plat = (r.get("platform") or r.get("platform_code") or stop.get("platform_code") or "-")
        track = (r.get("track") or r.get("track_code") or "-")
        label = train_label(trip, route)

        for day in services.get(trip["service_id"], ()):
            for kind, field, skip in (("dep", "departure_time", is_last),
                                      ("arr", "arrival_time", is_first)):
                if skip or not r.get(field):
                    continue
                when = service_instant(day, parse_gtfs_time(r[field]))
                if not (lo <= when <= hi):
                    continue
                row = {
                    "ts": int(when.timestamp()),
                    "time": when.astimezone(TZ).strftime("%H:%M"),
                    "train": label,
                    "plat": ascii_fold(str(plat)) or "-",
                    "track": ascii_fold(str(track)) or "-",
                }
                if kind == "dep":
                    row["dest"] = stop_name(last[r["trip_id"]][1])
                else:
                    row["from"] = stop_name(first[r["trip_id"]][1])
                out[slug][kind].append(row)

    feed_version = ""
    for r in read_csv(zf, "feed_info.txt"):
        feed_version = r.get("feed_version") or r.get("feed_start_date") or ""
        break

    docs = {}
    for slug, name in STATIONS.items():
        for kind in ("dep", "arr"):
            out[slug][kind].sort(key=lambda t: t["ts"])
        docs[slug] = {
            "station": ascii_fold(name),
            "generated": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "feed_version": feed_version,
            **out[slug],
        }

    if inspect:
        print("stop_times columns:", cols)
        print("stop_ids per station:", {s: sorted(i) for s, i in st_ids.items()})
        for slug, d in docs.items():
            print(f"\n{slug}: {len(d['dep'])} departures, {len(d['arr'])} arrivals")
            for kind in ("dep", "arr"):
                for t in d[kind][:5]:
                    print(" ", kind, t)
    return docs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--zip", help="use a local GTFS zip instead of downloading")
    ap.add_argument("--inspect", action="store_true", help="print samples, write nothing")
    args = ap.parse_args()

    raw = Path(args.zip).read_bytes() if args.zip else download(FEED_URL)
    with zipfile.ZipFile(io.BytesIO(raw)) as zf:
        docs = build(zf, inspect=args.inspect)
    if args.inspect:
        return

    for slug, d in docs.items():
        if not d["dep"] and not d["arr"]:
            # Never overwrite good data with an empty file (bad feed day).
            raise SystemExit(f"{slug}: no trains in window - refusing to write")
    OUT_DIR.mkdir(exist_ok=True)
    for slug, d in docs.items():
        (OUT_DIR / f"{slug}.json").write_text(
            json.dumps(d, ensure_ascii=True, separators=(",", ":")), encoding="utf-8")
        print(f"wrote data/{slug}.json: {len(d['dep'])} dep, {len(d['arr'])} arr")


if __name__ == "__main__":
    main()
