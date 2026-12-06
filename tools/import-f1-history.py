"""Convert a verified F1DB JSON release into GridWalk's season packages."""

import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import zipfile


def pack_zip(path, digest):
    with path.open("rb") as stream:
        actual = hashlib.file_digest(stream, "sha256").hexdigest()
    if actual != digest:
        raise ValueError(f"F1DB release checksum differs: {actual}")
    return zipfile.ZipFile(path)


def load(archive, table):
    return json.loads(archive.read(f"f1db-{table}.json"))


def calendar_details(archive):
    circuits = {row["id"]: row["fullName"] for row in load(archive, "circuits")}
    seasons = defaultdict(dict)
    for race in load(archive, "races"):
        sessions = []
        for prefix, title in (("preQualifying", "预排位赛"), ("freePractice1", "第一节练习"),
                              ("freePractice2", "第二节练习"), ("freePractice3", "第三节练习"),
                              ("freePractice4", "第四节练习"), ("qualifying1", "第一节排位"),
                              ("qualifying2", "第二节排位"), ("qualifying", "排位赛"),
                              ("sprintQualifying", "冲刺排位赛"), ("sprintRace", "冲刺赛"),
                              ("warmingUp", "热身"), ("", "正赛")):
            date = race.get(prefix + "Date" if prefix else "date")
            if date:
                time = race.get(prefix + "Time" if prefix else "time")
                sessions.append({"title": title, "start": f"{date}T{time}:00Z" if time else date})
        seasons[str(race["year"])][str(race["round"])] = {
            "number": race["round"], "name": race.get("officialName") or race.get("name") or race["grandPrixId"],
            "date": race["date"], "circuit": circuits[race["circuitId"]],
            "sessions": sorted(sessions, key=lambda item: item["start"])
        }
    return seasons


def grouped(rows):
    output = defaultdict(list)
    for row in rows:
        output[row["raceId"]].append(row)
    for group in output.values():
        group.sort(key=lambda row: row["positionDisplayOrder"])
    return output


def standing_rows(rows, key, names):
    return [{"id": row[key], "name": names[row[key]], "position": row["positionText"],
             "points": row["points"]} for row in rows]


def constructor_rows(rows, names, engines):
    return [{"id": f"{row['constructorId']}:{row['engineManufacturerId']}",
             "name": (names[row["constructorId"]] if row["constructorId"] == row["engineManufacturerId"]
                      else f"{names[row['constructorId']]} – {engines[row['engineManufacturerId']]}"),
             "position": row["positionText"], "points": row["points"]} for row in rows]


def result_rows(rows, drivers, constructors):
    entries = []
    for row in rows:
        driver, constructor = row["driverId"], row.get("constructorId")
        result = {"id": driver, "name": drivers[driver], "position": row["positionText"],
                  "team": constructors.get(constructor, "")}
        for source, display in (("points", "points"), ("laps", "laps"), ("time", "time"),
                                ("gap", "gap"), ("reasonRetired", "status"), ("driverNumber", "number"),
                                ("q1", "q1"), ("q2", "q2"), ("q3", "q3"),
                                ("sharedCar", "sharedCar"), ("gridPositionText", "grid")):
            value = row.get(source)
            if value is not None:
                result[display] = value
        entries.append(result)
    return entries


def standings_buckets(driver_standings, team_standings, race, drivers, teams, engines):
    race_id = race["id"]
    output = [{"title": "车手", "rows": standing_rows(driver_standings[race_id], "driverId", drivers)}]
    if race["year"] >= 1958:
        if not team_standings[race_id]:
            raise ValueError(f"No constructor standings at {race['year']}/{race['round']}")
        output.append({"title": "车队", "rows": constructor_rows(team_standings[race_id], teams, engines)})
    return output


def convert(archive, release):
    drivers = {row["id"]: row["name"] for row in load(archive, "drivers")}
    teams = {row["id"]: row["name"] for row in load(archive, "constructors")}
    engines = {row["id"]: row["name"] for row in load(archive, "engine-manufacturers")}
    races = {row["id"]: row for row in load(archive, "races")}
    main = grouped(load(archive, "races-race-results"))
    sprints = grouped(load(archive, "races-sprint-race-results"))
    extra_sessions = [
        (identifier, title, grouped(load(archive, f"races-{identifier}-results")))
        for identifier, title in (
            ("qualifying", "排位赛"), ("sprint-qualifying", "冲刺排位赛"),
            ("pre-qualifying", "预排位赛"), ("qualifying-1", "第一节排位"),
            ("qualifying-2", "第二节排位"), ("free-practice-1", "第一节练习"),
            ("free-practice-2", "第二节练习"), ("free-practice-3", "第三节练习"),
            ("free-practice-4", "第四节练习")
        )
    ]
    driver_standings = grouped(load(archive, "races-driver-standings"))
    team_standings = grouped(load(archive, "races-constructor-standings"))
    seasons = defaultdict(list)
    for race_id in sorted(main, key=lambda key: (races[key]["year"], races[key]["round"])):
        race = races[race_id]
        year, number, date = race["year"], race["round"], race["date"]
        if not driver_standings[race_id]:
            raise ValueError(f"No driver standings at {year}/{number}")
        race_name = race.get("officialName") or race.get("name") or race["grandPrixId"]
        rounds = seasons[year]
        if rounds and rounds[-1]["number"] >= number:
            raise ValueError(f"Duplicate round in {year}: {number}")
        sessions = [{"id": "race", "title": "正赛", "rows": result_rows(main[race_id], drivers, teams)}]
        if sprints[race_id]:
            sessions.insert(0, {"id": "sprint", "title": "冲刺赛", "rows": result_rows(sprints[race_id], drivers, teams)})
        for identifier, title, results in extra_sessions:
            if results[race_id]:
                sessions.append({"id": identifier, "title": title,
                                 "rows": result_rows(results[race_id], drivers, teams)})
        rounds.append({"number": number, "name": race_name, "date": date, "sessions": sessions,
                       "standings": standings_buckets(driver_standings, team_standings, race, drivers, teams, engines)})
    if not seasons or min(seasons) != 1950 or set(seasons) != set(range(1950, max(seasons) + 1)):
        raise ValueError("Expected continuously covered F1 seasons starting in 1950")
    for year, rounds in sorted(seasons.items()):
        yield {"version": 1, "series": "F1", "season": str(year), "source": "F1DB",
               "sourceUrl": f"https://github.com/f1db/f1db/releases/tag/{release}", "license": "CC BY 4.0",
               "standingsBasis": "published-archive", "rounds": rounds}


def fill_qualifying(archive, release, directory):
    """Add missing classifications while preserving newer local results and steward corrections."""
    drivers = {r["id"]: r["name"] for r in load(archive, "drivers")}
    teams = {r["id"]: r["name"] for r in load(archive, "constructors")}
    races = {r["id"]: r for r in load(archive, "races")}
    archives = {}
    changed = set()
    for kind, title in [("qualifying", "排位赛"), ("qualifying-1", "第一节排位"), ("qualifying-2", "第二节排位"),
                        ("sprint-qualifying", "冲刺排位赛")]:
        for race_id, rows in grouped(load(archive, f"races-{kind}-results")).items():
            race = races[race_id]
            path = directory / f"f1-{race['year']}.json"
            if path not in archives:
                archives[path] = json.loads(path.read_bytes())
            rounds = archives[path]["rounds"]
            weekend = next((r for r in rounds if r["number"] == race["round"] and r["date"] == race["date"]), None)
            if weekend is None or any(s["id"] == kind for s in weekend["sessions"]):
                continue
            weekend["sessions"].append(dict(id=kind, title=title, rows=result_rows(rows, drivers, teams),
                                            sourceUrl=f"https://github.com/f1db/f1db/releases/tag/{release}"))
            changed.add(path)
    for path in sorted(changed):
        path.write_text(json.dumps(archives[path], ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--release", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--calendar-only", action="store_true", help="write the compact calendar resource to --output")
    parser.add_argument("--fill-qualifying", action="store_true", help="fill missing qualifying sessions in existing season files")
    args = parser.parse_args()
    if not re.fullmatch(r"v\d+\.\d+\.\d+", args.release) or not re.fullmatch(r"[a-f0-9]{64}", args.sha256):
        parser.error("expected F1DB release tag and lowercase SHA-256")
    with pack_zip(args.archive, args.sha256) as archive:
        if args.fill_qualifying:
            fill_qualifying(archive, args.release, args.output)
            return
        if args.calendar_only:
            args.output.write_text(json.dumps(calendar_details(archive), ensure_ascii=False, separators=(",", ":")),
                                   encoding="utf8")
            return
        seasons = list(convert(archive, args.release))
    totals = Counter()
    args.output.mkdir(parents=True, exist_ok=True)
    for package in seasons:
        year = package["season"]
        destination = args.output / f"f1-{year}.json"
        temporary = destination.with_suffix(".tmp")
        temporary.write_text(json.dumps(package, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf8")
        temporary.replace(destination)
        for event in package["rounds"]:
            totals["rounds"] += 1
            for session in event["sessions"]:
                totals[session["id"]] += 1
                totals["resultRows"] += len(session["rows"])
            totals["standingsRows"] += sum(len(table["rows"]) for table in event["standings"])
    print(json.dumps({"first": seasons[0]["season"], "last": seasons[-1]["season"], "seasons": len(seasons), **totals}))


if __name__ == "__main__":
    main()
