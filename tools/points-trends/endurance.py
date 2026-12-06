"""Rebuild FE and WEC cumulative scores from FIA season matrices and Al Kamel PDFs.

Run from the repository root: python tools/points-trends/endurance.py
Requires requests, beautifulsoup4 and the Poppler pdftotext executable.
The archive is a retrospective of the final classifications and revisions.
"""
import argparse
from collections import defaultdict
import csv
from decimal import Decimal
from functools import lru_cache
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import sys
import unicodedata
import xml.etree.ElementTree as ET
from urllib.parse import quote, urljoin

from bs4 import BeautifulSoup
import requests

RAW = Path(__file__).resolve().parents[2] / "entry/src/main/resources/rawfile"
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "backend"))
from season_rankings import fia_position, group_name
from fe_sessions import championship_scores
NUMBER = re.compile(r"-?(?:\d+(?:[.,]\d+)?|[.,]\d+)\Z")
NET_RULE = "https://www.24h-lemans.com/en/news/modification-of-wec-points-scoring-in-for-constructors-in-lm-p1-6232"


def decimal(value):
    text = str(value).strip()
    return Decimal(text.replace(",", ".")) if NUMBER.fullmatch(text) else None


def json_number(value):
    return int(value) if value == int(value) else float(value)


def slug(value):
    return "".join(c for c in unicodedata.normalize("NFKD", value.casefold()) if c.isalnum())


def read(url, cache):
    path = cache / hashlib.sha256(url.encode()).hexdigest()
    if not path.exists():
        res = requests.get(url, timeout=(8, 30))
        res.raise_for_status()
        path.write_bytes(res.content)
    return path.read_bytes()


def parse_html(body, series, kind, cls):
    result = []
    page = BeautifulSoup(body, "html.parser")
    for table in page.select("table"):
        title = table.select_one("th.table-head")
        if not title:
            continue
        headers = table.select("tr")[1].select("th")
        if len(headers) < 3 or headers[1].get_text(strip=True).lower() != kind:
            continue
        if group_name(series, title.get_text(" ", strip=True)) != cls:
            continue
        previous = None
        for tr in table.select("tr:has(td.position)"):
            tied_to, previous = previous, None
            name = tr.select_one("td .name")
            if not name:
                continue
            pts = tr.select("td.pts")
            values = []
            for cell in pts:
                base = cell.select_one(".pt_base")
                text = base.get_text(strip=True) if base is not None else "".join(cell.find_all(string=True, recursive=False)).strip()
                score = decimal(text)
                if text and score is None:
                    break
                # An empty participant cell is a non-start; a zero is a published score.
                values.append(score)
            if len(values) != len(pts) or not values:
                continue
            total = decimal(tr.select_one("td.points").get_text(strip=True).removesuffix("pts"))
            rank = fia_position(tr.select_one("td.position").get_text(strip=True), total, tied_to)
            if rank is not None:
                previous = (rank, total)
                result.append((name.get_text(" ", strip=True), str(rank), total, values, None, title.get_text(" ", strip=True)))
    return result


def pdf_lines(page):
    grouped = defaultdict(list)
    for word in page.findall(".//{*}word"):
        attrs = word.attrib
        x = (float(attrs["xMin"]) + float(attrs["xMax"])) / 2
        grouped[round(float(attrs["yMin"]), 1)].append((x, word.text))
    return {y: sorted(words) for y, words in grouped.items()}


def parse_pdf(body, rounds, cache):
    if not body.startswith(b"%PDF-"):
        raise ValueError("Expected a published standings PDF")
    converted = cache / (hashlib.sha256(body).hexdigest() + ".bbox.xml")
    if not converted.exists():
        bbox = subprocess.run(["pdftotext", "-enc", "UTF-8", "-bbox-layout", "-", "-"],
                              input=body, capture_output=True, check=True, timeout=45).stdout
        converted.write_bytes(bbox)
    bbox = converted.read_bytes()
    result = []
    for page in ET.fromstring(bbox[bbox.index(b"<html"):]).findall(".//{*}page"):
        lines = pdf_lines(page)
        race_header = next(((y, cols) for y, cols in lines.items()
                            if sum(text.lower() == "race" for _, text in cols) == rounds), None)
        if race_header is None:
            continue
        y, race_cols = race_header
        band = [(x, text.lower().strip(".")) for yy, cols in lines.items() if abs(y - yy) < 25 for x, text in cols]
        poles = [x for x, text in band if text == "pole"]
        races = [x for x, text in race_cols if text.lower() == "race"]
        if poles and (len(poles) != rounds or not all(p < r for p, r in zip(sorted(poles), sorted(races)))):
            continue
        columns = sorted(poles + races)
        pos = next((x for x, word in band if word == "pos"), None)
        total = next((x for x, word in band if word == "total"), None)
        net = next((x for x, word in band if word == "net"), None)
        nation = next((x for x, word in band if word == "nat"), None)
        car = next((x for x, word in band if word == "nr"), None)
        if pos is None or total is None:
            continue
        name_end = min(x for x in [nation, total, columns[0]] if x is not None) - 9
        for yy, row in lines.items():
            if yy < y + 7 or abs(row[0][0] - pos) > 11 or not row[0][1].isdigit():
                continue
            row = sorted(word for baseline, fragment in lines.items() if abs(yy - baseline) < .35
                         for word in fragment)
            name = " ".join(word for x, word in row[1:] if x < name_end and (car is None or abs(x - car) > 7))
            totals = [decimal(word) for x, word in row if abs(x - total) < 10 and decimal(word) is not None]
            nets = [decimal(word) for x, word in row if net and abs(x - net) < 10 and decimal(word) is not None]
            if not name or len(totals) != 1 or (net and len(nets) != 1):
                continue
            cells = [None] * len(columns)
            for x, word in row:
                if x < columns[0] - 10 or x > columns[-1] + 10 or abs(x - total) < 10:
                    continue
                i = min(range(len(columns)), key=lambda j: abs(x - columns[j]))
                if abs(x - columns[i]) > 10 or cells[i] is not None:
                    break
                if word in ("/", "DNS", "DNR", "-"):
                    continue
                # * denotes a non-classification in these timing sheets.
                score = Decimal(0) if word == "*" else decimal(word)
                if score is None:
                    break
                cells[i] = score
            else:
                values = ([None if a is None and b is None else (a or 0) + (b or 0)
                           for a, b in zip(cells[::2], cells[1::2])] if poles else cells)
                result.append((name, row[0][1], totals[0], values, nets[0] if nets else None, ""))
    return result


@lru_cache(maxsize=4)
def source_rows(url, length, cache, series, kind, cls):
    data = read(url, cache)
    return parse_pdf(data, length, cache) if data.startswith(b"%PDF-") else parse_html(data, series, kind, cls)


def fe_event_awards(events, name, kind):
    awards = []
    for event in events:
        if not event.get("classification") or not event.get("pointsSource"):
            return None
        matching = [r for r in event["classification"]
                    if slug(name) in ([slug(n) for n in r["drivers"]] if kind == "drivers" else [slug(r["team"])])]
        if kind == "teams" and not matching:
            return None
        if any(r.get("roundPoints") is None for r in matching):
            return None
        awards.append(sum(decimal(r["roundPoints"]) for r in matching) if matching else None)
    return awards


@lru_cache(maxsize=8)
def fe_csv_matrix(driver_source, kind, length, cache):
    if not driver_source.lower().endswith(".csv"):
        return None, {}
    index = urljoin(driver_source, "index.json")
    files = json.loads(read(index, cache))["items"]
    names = [x["fileName"] for x in files
             if x["fileName"].lower().lstrip("_") == f"{kind} championship.csv"]
    if len(names) != 1:
        return None, {}
    source = urljoin(index, quote(names[0]))
    csv_text = read(source, cache).decode("utf-8-sig")
    scores = championship_scores(csv_text)
    result = {}
    for r in csv.DictReader(io.StringIO(csv_text), delimiter=";"):
        name = " ".join(filter(None, [r.get("DRIVER_NAME"), r.get("DRIVER_LASTNAME")])) or r["Participant"]
        key = slug(name)
        awards = [decimal(scores.get(i, {}).get(key, {}).get("roundPoints")) for i in range(1, length + 1)]
        result[key] = (name, r["Pos"], decimal(r["Points"]), awards, None, "")
    return source, result


def validated_curve(candidate, events, count_best, drop_one):
    name, rank, total, awards, net, title = candidate
    if len(awards) != len(events):
        return None
    valid = [score for score in awards if score is not None]
    if not valid:
        return None
    result = []
    for stop in range(1, len(events) + 1):
        prefix = awards[:stop]
        earned = sum(x or 0 for x in prefix)
        if count_best:
            le_mans = next(i for i, e in enumerate(events) if "le mans" in e["name"].lower())
            others = [x or 0 for i, x in enumerate(prefix) if i != le_mans]
            earned = sum(sorted(others, reverse=True)[:5]) + ((prefix[le_mans] or 0) if stop > le_mans else 0)
        elif drop_one and stop == len(events) and earned != total:
            # In the inaugural FE season the worst eligible result could be dropped.
            # Only apply if the organiser's published net exactly shows this deduction.
            if min(x or 0 for x in prefix) == earned - total:
                earned = total
        result.append(json_number(earned) if any(x is not None for x in prefix) else None)
    if result[-1] != (net if net is not None else total):
        return None
    if net is not None and sum(valid) != total:
        return None
    return result


FE_TROPHY_SOURCE = "https://www.fiaformulae.com/en/news/508019"
FE_TROPHY_RULE = "https://www.fiaformulae.com/en/news/races/formula-e-launches-manufacturers-trophy-in-season-10"


def inaugural_fe_trophy(events):
    suppliers = {"Andretti": "Porsche", "TAG": "Porsche", "Jaguar": "Jaguar", "Envision": "Jaguar",
                 "NEOM": "Nissan", "Nissan": "Nissan", "Maserati": "Stellantis", "DS": "Stellantis",
                 "MAHINDRA": "Mahindra", "ABT": "Mahindra", "ERT": "ERT"}
    finals = {"Jaguar": 455, "Porsche": 451, "Nissan": 273, "Stellantis": 263, "Mahindra": 95, "ERT": 23}
    curves = {name: [] for name in finals}
    for event in events:
        entries = {maker: [] for maker in finals}
        for row in event["classification"]:
            entries[suppliers[row["team"].split()[0]]].append(row)
        for maker, cars in entries.items():
            if not cars:
                raise ValueError(f'Missing {maker} at {event["name"]}')
            finish = sorted((c["points"] or 0 for c in cars), reverse=True)[:2]
            bonus = sum(c["polePoints"] + c["fastestLapPoints"] for c in cars)
            previous = curves[maker][-1] if curves[maker] else 0
            curves[maker].append(previous + sum(finish) + bonus)
    if {k: v[-1] for k, v in curves.items()} != finals:
        raise ValueError("2023–24 manufacturers trophy differs from published totals")
    return {"kind": "manufacturers", "className": "", "source": FE_TROPHY_SOURCE,
            "scoringRule": FE_TROPHY_RULE, "roundSources": sorted({e["pointsSource"] for e in events}),
            "rows": [{"id": slug(k), "name": k, "values": v} for k, v in curves.items()]}


def build(series, season, tables, cache):
    season_data = json.loads((RAW / "offline" / f"series-{series}-{season}.json").read_bytes())
    events = sorted((e for e in season_data["events"] if e["status"] == "completed"), key=lambda e: e["round"])
    if [e["round"] for e in events] != list(range(1, len(events) + 1)):
        raise ValueError(f"Ambiguous event order for {series} {season}")
    result = {"series": series, "season": season,
              "rounds": [{"id": e["id"], "label": e["name"]} for e in events], "tables": []}
    for table in tables:
        kind, cls, source = table["table"], table["className"], table["source"]
        if (series, season, kind) == ("fe", "2023-2024", "manufacturers"):
            result["tables"].append(inaugural_fe_trophy(events))
            continue
        matrix = source_rows(source, len(events), cache, series, kind, cls)
        csv_source, csv_rows = (fe_csv_matrix(events[-1].get("pointsSource", ""), kind, len(events), cache)
                                if series == "fe" else (None, {}))
        best = (series, season, kind, cls) == ("wec", "2012", "manufacturers", "LMP1")
        rows = []
        secondary = set()
        # On some FIA pages a short, provisional row survives alongside the same
        # entrant's final one. Never place its partial total at the last round.
        final_rows = {(c[0], c[1]) for c in matrix if len(c[3]) == len(events)}
        partial_rows = {(c[0], c[1]) for c in matrix if len(c[3]) < len(events)} - final_rows
        final_names = {n for n, _ in final_rows}
        roster = [r for r in table["rows"]
                  if not (r["name"] in final_names and (r["name"], str(r["position"])) in partial_rows)]
        names = [r["name"] for r in roster]
        for row in roster:
            name, rank, total = row["name"], str(row["position"]), decimal(row["points"])
            curves = set()
            csv_row = csv_rows.get(slug(name))
            if csv_row and csv_row[2] == total:
                curve = validated_curve(csv_row, events, False, False)
                if curve is not None:
                    curves.add(tuple(curve))
                    secondary.add(csv_source)
            for candidate in ([] if curves else matrix):
                if slug(candidate[0]) != slug(name) or candidate[1] != rank or total not in (candidate[2],candidate[4]):
                    continue
                curve = validated_curve(candidate, events, best, (series, season, kind) == ("fe", "2014-2015", "drivers"))
                if curve is not None:
                    curves.add(tuple(curve))
            if not curves and series == "fe" and kind in ("drivers", "teams"):
                awards = fe_event_awards(events, name, kind)
                if awards:
                    curve = validated_curve((name, rank, total, awards, None, ""), events, False, False)
                    if curve is not None:
                        curves.add(tuple(curve))
                        secondary.update(e["pointsSource"] for e in events)
            # Mixed-class or duplicate entrant labels can resolve to different rows.
            # Keep the official endpoint if the round-by-round series is ambiguous.
            values = list(curves.pop()) if len(curves) == 1 else [None] * (len(events) - 1) + [json_number(total)]
            display = name if names.count(name) == 1 else (name + " " + (row.get("detail") or rank))
            ident = slug(display)
            existing = next((r for r in rows if r["id"] == ident), None)
            if existing and existing["name"] == display and existing["values"] == values:
                continue
            rows.append({"id": ident if existing is None else f"{ident}-{rank}", "name": display, "values": values})
        target = {"kind": kind, "className": cls, "rows": rows, "source": source}
        if best:
            target["scoringRule"] = NET_RULE
        if secondary:
            target["roundSources"] = sorted(secondary)
        result["tables"].append(target)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path(".cache/points-trends/fia"))
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    catalog = json.loads((RAW / "regional-season-standings.json").read_bytes())
    directory = RAW / "points-trends"
    directory.mkdir(exist_ok=True)
    for key, tables in sorted(catalog.items()):
        series, season = key.split(":")
        if series not in ("wec", "fe"):
            continue
        result = build(series, season, tables, args.cache)
        text = json.dumps(result, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
        (directory / f"{series}-{season}.json").write_bytes((text + "\n").encode())
        rows = [r for t in result["tables"] for r in t["rows"]]
        print(key, sum(any(v is not None for v in r["values"][:-1]) for r in rows), "/", len(rows),flush=True)


if __name__ == "__main__":
    main()
