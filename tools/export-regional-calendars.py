"""Export the public calendar fields from a local GridWalk service to stdout."""

import json
import sys
from urllib.request import urlopen


def export(last_year):
    labels = {
        "wec": [*range(2012, 2018), "2018-2019", "2019-2020", *range(2021, last_year + 1)],
        "fe": [f"{end - 1}-{end}" for end in range(2015, last_year + 1)],
        "indycar": range(1996, last_year + 1),
    }
    archive = {}
    for series, seasons in labels.items():
        for season in map(str, seasons):
            end = int(season[-4:])
            key = f"season-{end - 2014}" if series == "fe" else season
            with urlopen(f"http://127.0.0.1:8787/series/{series}/{key}", timeout=15) as response:
                data = json.load(response)
            if (data["series"] != series or data["season"] != end or not data["events"]
                    or (series == "fe" and data.get("seasonNumber") != end - 2014)):
                raise ValueError(f"Missing calendar for {series}/{season}")
            calendar = {field: data[field] for field in ("series", "season", "seasonNumber", "attribution",
                        "source", "license", "article", "calendarSource", "sessionDateSource") if data.get(field)}
            calendar["gap"] = "随包历史赛历"
            calendar["coverage"] = "bundled-calendar"
            calendar["events"] = [{field: event[field] for field in ("id", "round", "name", "circuit", "date",
                                   "weekendStartDate", "weekendEndDate", "status", "source") if event.get(field)}
                                  for event in data["events"]]
            archive[f"{series}-{season}"] = calendar
    return archive


if __name__ == "__main__":
    print(json.dumps(export(int(sys.argv[1])), separators=(",", ":")))
