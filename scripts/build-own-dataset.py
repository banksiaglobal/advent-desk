#!/usr/bin/env python3
"""Builds the Advent Desk own dataset (the files in own-dataset/).

  humidity-history.csv   hourly air humidity at the warehouse, from Open-Meteo
  lots.csv               lots with expiration dates around every edge of the next-lot rule
  storm-forecast.csv     the last seven days of the humidity history, day by day

The files are committed, so nobody has to run this to install Advent Desk. Run it
to rebuild them, for example for another period:

  python3 scripts/build-own-dataset.py                     # both files
  python3 scripts/build-own-dataset.py --offline           # no network: lots.csv and storm-forecast.csv
  python3 scripts/build-own-dataset.py --from 2026-10-01 --to 2026-12-05

Only the Python standard library is used.
"""
import argparse
import csv
import datetime
import json
import os
import random
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "own-dataset")

# The CrunchCo warehouse, as in locations.csv of the contest dataset
LOCATION = "LOC-WARE-001"
LATITUDE = 40.26407
LONGITUDE = -76.79541

# The last day of the contest dataset. The expiration dates of the lots are laid
# out around it, so on that day every case of the next-lot rule is present.
SNAPSHOT = datetime.date(2026, 12, 11)

ARCHIVE = "https://archive-api.open-meteo.com/v1/archive"
HOURLY = ["relative_humidity_2m", "temperature_2m", "dew_point_2m", "precipitation"]


def build_humidity(first, last):
    """Hourly values of Open-Meteo's historical weather data for the warehouse."""
    query = urllib.parse.urlencode({
        "latitude": LATITUDE, "longitude": LONGITUDE,
        "start_date": first, "end_date": last,
        "hourly": ",".join(HOURLY), "timezone": "UTC",
    })
    request = urllib.request.Request(ARCHIVE + "?" + query, headers={"User-Agent": "advent-desk-dataset-builder"})
    with urllib.request.urlopen(request, timeout=60) as response:
        hourly = json.load(response)["hourly"]

    rows = []
    for i, time in enumerate(hourly["time"]):
        humidity = hourly["relative_humidity_2m"][i]
        if humidity is None:
            continue  # the archive has no value for this hour yet
        rows.append([
            time.replace("T", " ") + ":00", LOCATION, humidity,
            hourly["temperature_2m"][i], hourly["dew_point_2m"][i], hourly["precipitation"][i],
        ])
    path = os.path.join(OUT, "humidity-history.csv")
    with open(path, "w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["ReadingTime", "LocationId", "RelativeHumidity", "Temperature", "DewPoint", "Precipitation"])
        writer.writerows(rows)
    return path, len(rows)


# Days between the snapshot and the expiration date. Around the edges of the rule:
# expired (before the day), too close to ship (fewer than 21 days left), shippable.
OFFSETS = [-40, -12, -1, 0, 1, 7, 14, 20, 21, 22, 30, 45, 60, 90, 180, 365]
PARTS = 16
LOTS_PER_PART = 3


def build_lots():
    """Three lots for each of the 16 parts, in the format of productInventory.csv."""
    numbers = random.Random(20261211)
    rows = []
    for part in range(1, PARTS + 1):
        for n in range(1, LOTS_PER_PART + 1):
            # Walk the list so that every part gets three different cases and every
            # case is used three times
            offset = OFFSETS[((part - 1) + (n - 1) * 6) % len(OFFSETS)]
            expires = datetime.datetime.combine(SNAPSHOT + datetime.timedelta(days=offset), datetime.time(12, 0))
            rows.append([
                "own-lot-PART%03d-%02d" % (part, n), LOCATION, "PART%03d" % part,
                numbers.randrange(4, 61) * 10, "Each", expires.strftime("%Y-%m-%d %H:%M:%S"),
            ])
    path = os.path.join(OUT, "lots.csv")
    with open(path, "w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["id", "LocationId", "ProductId", "Quantity", "UoM", "ExpirationDate"])
        writer.writerows(rows)
    return path, len(rows)


def build_storm(days=7):
    """The last days of humidity-history.csv gathered into days, for the storm scenario."""
    by_day = {}
    with open(os.path.join(OUT, "humidity-history.csv"), newline="", encoding="utf-8") as file:
        for row in csv.DictReader(file):
            by_day.setdefault(row["ReadingTime"][:10], []).append(row)
    rows = []
    for offset, day in enumerate(sorted(by_day)[-days:]):
        hours = by_day[day]
        humidity = [float(hour["RelativeHumidity"]) for hour in hours]
        rows.append([
            offset, day, "%.1f" % (sum(humidity) / len(humidity)), "%g" % max(humidity), "%g" % min(humidity),
            "%.1f" % (sum(float(hour["Temperature"]) for hour in hours) / len(hours)),
            "%.1f" % sum(float(hour["Precipitation"]) for hour in hours),
        ])
    path = os.path.join(OUT, "storm-forecast.csv")
    with open(path, "w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["DayOffset", "HistoryDay", "RelativeHumidity", "PeakHumidity", "LowHumidity", "Temperature", "Precipitation"])
        writer.writerows(rows)
    return path, len(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--from", dest="first", default="2026-10-01", help="first day of the humidity history")
    parser.add_argument("--to", dest="last", default="2026-12-05", help="last day of the humidity history")
    parser.add_argument("--offline", action="store_true", help="do not call Open-Meteo, keep humidity-history.csv as it is")
    args = parser.parse_args()

    os.makedirs(OUT, exist_ok=True)
    if not args.offline:
        path, count = build_humidity(args.first, args.last)
        print("%s: %d readings, %s to %s" % (os.path.relpath(path, ROOT), count, args.first, args.last))
    path, count = build_lots()
    print("%s: %d lots" % (os.path.relpath(path, ROOT), count))
    path, count = build_storm()
    print("%s: %d days" % (os.path.relpath(path, ROOT), count))


if __name__ == "__main__":
    main()
