#!/usr/bin/env python3
"""Check a fixed land-use industry survey and print one row per day in cents."""
import argparse
import csv
import re
import sys
from collections import Counter
from pathlib import Path

COLUMNS = (
    "firms workers positions solvent negative entry exit over protected_over short loss7 "
    "debt excess cash profit net capital entry_capital dividends interest "
    "sales cost tax payroll rent inputs shipping local retail outside repairs units "
    "inventory production bids filled lost"
).split()


def number(text):
    if not isinstance(text, str) or re.fullmatch(r"-?[0-9]{1,19}", text) is None:
        raise ValueError("Expected an integer")
    value = int(text)
    if not -(1 << 63) <= value < (1 << 63):
        raise ValueError("Number outside Int64")
    return value


def parse(path):
    result = {}
    with path.open(newline="", encoding="utf-8") as stream:
        rows = csv.DictReader(stream)
        header = rows.fieldnames or []
        if len(set(header)) != len(header) or set(["day", "use"] + COLUMNS) - set(header):
            raise ValueError("Missing or duplicate columns. Use the detailed economy survey.")
        for line, row in enumerate(rows, 2):
            if None in row or any(v in ("", None) for v in row.values()):
                raise ValueError(f"Incomplete row {line}")
            day, sector = number(row["day"]), row["use"]
            if day < 1 or sector.strip() != sector or sector in result.setdefault(day, {}):
                raise ValueError(f"Invalid or duplicate record at row {line}")
            values = {col: number(row[col]) for col in COLUMNS}
            for field, value in values.items():
                if field not in {"net", "capital", "profit", "tax", "cash"} and value < 0:
                    raise ValueError(f"Negative {field} at row {line}")
            v = values
            if not (v["firms"] > 0 and v["workers"] <= v["positions"] <= 10_000 * v["firms"]
                    and v["cash"] >= -v["debt"]
                    and v["over"] <= v["excess"] <= v["debt"] - 20_000 * v["over"]
                    and v["protected_over"] <= v["over"] <= v["firms"]
                    and bool(v["excess"]) == bool(v["over"])
                    and max(v["negative"], v["short"], v["loss7"], v["solvent"]) <= v["firms"]
                    and v["filled"] + v["lost"] == v["bids"]
                    and v["capital"] == v["entry_capital"] - v["dividends"]
                    and v["sales"] >= v["retail"] + v["local"] + v["outside"] + v["repairs"]
                    and v["net"] == v["sales"] - v["cost"] - v["tax"] + v["capital"]):
                raise ValueError(f"Invalid cash flow, orders or counts for {sector} on day {day}")
            result[day][sector] = values
    return result


def summarize(days, count=None):
    if not days or min(days) != 1 or max(days) != len(days) or (count is not None and len(days) != count):
        raise ValueError("Empty, incomplete or nonconsecutive days")
    expected = {k: v["firms"] for k, v in days[1].items()}
    if sum(expected.values()) == 0:
        raise ValueError("No businesses")
    out = []
    for day in range(1, len(days) + 1):
        group = days[day]
        if expected != {k: v["firms"] for k, v in group.items()}:
            raise ValueError(f"Changed land use or missing sector on day {day}")
        sums = Counter()
        for sector, data in group.items():
            if day > 1 and days[day - 1][sector]["cash"] + data["net"] != data["cash"]:
                raise ValueError(f"Cash continuity failed for {sector} on day {day}")
            sums.update(data)
        out.append(dict(day=day, **sums, operating_cash=sums["net"] - sums["capital"],
                        insolvent=sums["firms"] - sums["solvent"]))
    return out


HOUSEHOLDS = (
    "day hour people workers working_age savings shopping retail leases repair_budget repairs "
    "declared paid fund breached_at_start within_old_limit still_over_old_limit vacant replaced peak_insolvent"
).split()


def check_households(path, report, opening_fund):
    # Compare independent household and firm panels. Do not count a new tenant
    # or a vacancy as an original borrower returning to its credit limit.
    previous = None
    with path.open(newline="", encoding="utf-8") as stream:
        rows = csv.DictReader(stream)
        header = rows.fieldnames or []
        if len(header) != len(set(header)) or set(HOUSEHOLDS) - set(header):
            raise ValueError("Missing or duplicate household columns")
        for summary in report:
            row = next(rows, None)
            if row is None or None in row or any(v in ("", None) for v in row.values()):
                raise ValueError("Incomplete household panel")
            v = {key: number(row[key]) for key in HOUSEHOLDS}
            if any(n < 0 and k != "savings" for k, n in v.items()):
                raise ValueError("Negative household count or flow")
            if previous is not None:
                if not (v["hour"] == previous["hour"] + 24
                        and v["breached_at_start"] == previous["breached_at_start"]
                        and v["replaced"] >= previous["replaced"]):
                    raise ValueError("Inconsistent household time or cohort")
                opening_fund = previous["fund"]
            before = v["fund"] + v["paid"] - v["declared"]
            if not (v["day"] == summary["day"]
                    and summary["workers"] <= v["workers"] <= v["people"]
                    and v["retail"] == summary["retail"] <= v["shopping"]
                    and v["repairs"] == summary["repairs"] <= v["repair_budget"] <= v["leases"] // 4
                    and v["declared"] == summary["dividends"]
                    and before >= 0 and (opening_fund is None or before == opening_fund)
                    and (v["within_old_limit"] + v["still_over_old_limit"] + v["vacant"]
                         + v["replaced"] == v["breached_at_start"] <= summary["firms"])):
                raise ValueError(f"Household, dividend or cohort mismatch on day {summary['day']}")
            previous = v
            summary.update(total_workers=v["workers"], people=v["people"], savings=v["savings"],
                           shopping=v["shopping"], paid=v["paid"], fund=v["fund"],
                           within_old_limit=v["within_old_limit"], still_over_old_limit=v["still_over_old_limit"],
                           vacant=v["vacant"], replaced=v["replaced"])
        if next(rows, None) is not None:
            raise ValueError("Unexpected household rows")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("industry_file", type=Path)
    parser.add_argument("--days", type=int)
    parser.add_argument("--sectors", type=int, help="expected number of distinct sectors")
    parser.add_argument("--firms", type=int, help="expected number of trading sites")
    parser.add_argument("--households", type=Path, help="EconomyHorizonTests households.csv")
    parser.add_argument("--opening-fund", type=int, help="dividend fund at the start, in cents")
    args = parser.parse_args()
    if args.opening_fund is not None and not args.households:
        parser.error("--opening-fund requires --households")
    try:
        days = parse(args.industry_file)
        report = summarize(days, args.days)
        if args.sectors is not None and len(days[1]) != args.sectors:
            raise ValueError("Unexpected sector count")
        if args.firms is not None and report[0]["firms"] != args.firms:
            raise ValueError("Unexpected firm count")
        if args.households:
            check_households(args.households, report, args.opening_fund)
    except (OSError, csv.Error, ValueError) as exc:
        parser.error(str(exc))
    writer = csv.DictWriter(sys.stdout, fieldnames=list(report[0]), lineterminator="\n")
    writer.writeheader()
    writer.writerows(report)


if __name__ == "__main__":
    main()
