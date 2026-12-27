#!/usr/bin/env python3
"""Regression checks for the CSV auditor. No game or player files are opened."""
import csv
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("audit-economy.py")
SCHEMA = runpy.run_path(str(SCRIPT))


class AuditTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.industry = Path(folder.name) / "industries.csv"
        self.households = Path(folder.name) / "households.csv"
        # Each morning the retailer receives 40, pays 10 and distributes 12.
        # The second firm starts overdrawn, then reaches its exact credit limit.
        self.rows, self.people = [], []
        for day in (1, 2):
            shop = dict.fromkeys(SCHEMA["COLUMNS"], 0)
            shop.update(day=day, use="retail", firms=1, positions=1, workers=1, solvent=1,
                        sales=40, retail=40, payroll=10, cost=10, profit=30, dividends=12,
                        capital=-12, net=18, cash=18*day)
            bank = dict.fromkeys(SCHEMA["COLUMNS"], 0)
            bank.update(day=day, use="office", firms=1, positions=1, solvent=1,
                        sales=1, outside=1, profit=1, net=1, cash=-46002+day,
                        over=2-day, excess=2-day, debt=46002-day)
            self.rows.extend((shop, bank))
            r = dict.fromkeys(SCHEMA["HOUSEHOLDS"], 0)
            r.update(day=day, hour=32+day*24, people=2, workers=1, working_age=2,
                     retail=40, shopping=50, declared=12, paid=10, fund=2*day,
                     breached_at_start=1, still_over_old_limit=2-day, within_old_limit=day-1)
            self.people.append(r)

    def audit(self, succeeds=False):
        for path, rows in ((self.industry, self.rows), (self.households, self.people)):
            with path.open("w", newline="") as f:
                if rows:
                    w = csv.DictWriter(f, fieldnames=rows[0])
                    w.writeheader()
                    w.writerows(rows)
        proc = subprocess.run([sys.executable, str(SCRIPT), str(self.industry), "--days", "2",
                               "--sectors", "2", "--firms", "2", "--households", str(self.households),
                               "--opening-fund", "0"], capture_output=True, text=True)
        if succeeds:
            self.assertEqual(proc.returncode, 0, proc.stderr)
            rows = list(csv.DictReader(proc.stdout.splitlines()))
            self.assertEqual([r["over"] for r in rows], ["1", "0"])
            self.assertEqual([r["operating_cash"] for r in rows], ["31", "31"])
        else:
            self.assertEqual(proc.returncode, 2, proc.stderr)
            self.assertEqual(proc.stdout, "")
            self.assertNotIn("Traceback", proc.stderr)

    def test_reconciles_exact_limit_and_dividends(self):
        self.audit(succeeds=True)

    def test_rejects_duplicate_missing_and_empty_surveys(self):
        saved = self.rows
        for records in (saved + saved[:1], saved[:-1], saved[:2], saved[::2], []):
            self.rows = records
            self.audit()

    def test_rejects_changed_balances_and_incomplete_numbers(self):
        for field, value in (("cash", 99), ("debt", 1), ("over", 1), ("net", "1.0"),
                             ("sales", ""), ("profit", "1_0"), ("cost", 2**63)):
            with self.subTest(field=field):
                old = self.rows[-1][field]
                self.rows[-1][field] = value
                self.audit()
                self.rows[-1][field] = old

    def test_rejects_stale_or_unfunded_household_claims(self):
        for field, value in (("fund", 0), ("paid", 9), ("retail", 10), ("vacant", 1),
                             ("hour", 56), ("repair_budget", 1), ("replaced", 1)):
            with self.subTest(field=field):
                old = self.people[-1][field]
                self.people[-1][field] = value
                self.audit()
                self.people[-1][field] = old
        self.people.pop()
        self.audit()


if __name__ == "__main__":
    unittest.main()
