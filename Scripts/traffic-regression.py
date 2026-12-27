"""Repeatable short runs for the two playable cities and three sizes x three seeds.

The executable fails on any 300 s wait. The diagnostic replay is evidence
about one checkpoint only. It can never turn a failing case into a pass.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import subprocess
import sys

# Labels, output archive, blocks per side, elapsed game days, map seed.
# The first two match the new-game menu. Cache drills affect the other cases.
cases = [
    ("northbank", "Northbank", 42, 10, None),
    ("metro", "Metro", 13, 30, None),
    ("regional", "Regional", 28, 30, 432),
    ("westport-1193", "Westport1193", 13, 45, 1193),
    ("northbank-971", "Northbank971", 42, 45, 971),
    ("westport-971", "Westport971", 13, 45, 971),
    ("regional-1193", "Regional1193", 28, 30, 1193),
    ("regional-971", "Regional971", 28, 30, 971),
    ("northbank-1193", "Northbank1193", 42, 10, 1193),
    ("northbank-432", "Northbank-432", 42, 10, 432),
    ("metro-432", "Metro-432", 13, 30, 432),
]


def replay(exe, file, dest, env):
    cmd = [exe, "--diagnose", str(file), "540"]
    log = dest.with_suffix(".log")
    with log.open("w", encoding="utf-8") as output:
        result = subprocess.run(cmd, stdout=output, stderr=subprocess.STDOUT, env=env)
    lines = log.read_text(encoding="utf-8").splitlines()
    verdict = [line for line in lines if line.startswith("Additional street time 540 s.")]
    ok = result.returncode == 0 and len(verdict) == 1 and "Removed 0. Over 90 s 0," in verdict[0]
    print(file.name, "REPLAY CLEAR" if ok else "REVIEW", *(verdict or [log]), flush=True)
    return ok


def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, default=root / "Build/FeliCity-QA.app/Contents/MacOS/FeliCity")
    parser.add_argument("--output", type=Path, default=root / "Reports/Playtest13/Acceptance")
    parser.add_argument("--jobs", type=int, choices=range(1, 9), default=2)
    parser.add_argument("--case", action="append", choices=[c[0] for c in cases])
    parser.add_argument("--replay", type=Path, action="append",
                        help="Recheck queues from a previous run. No new demand is scheduled.")
    args = parser.parse_args()
    exe, out = str(args.exe.resolve()), args.output.resolve()
    if args.case and args.replay:
        parser.error("choose cases or a replay")
    if not os.access(exe, os.X_OK):
        parser.error("build Felicity before running traffic checks")
    env = {key: value for key, value in os.environ.items() if not key.startswith("FEL_")}
    out.mkdir(parents=True, exist_ok=True)

    def test(case):
        name, filename, scale, days, seed = case
        archive = out / (filename + ".fel")
        log = out / (name + ".log")
        checkpoint = archive.with_suffix(".stalled.fel")
        cmd = [exe, "--endurance", str(scale), str(days), str(archive)]
        scope = env.copy()
        # Historical accelerated regression. The game's calendar is tested separately.
        scope['FEL_BATCH_CLOCK'] = '1'
        if seed is not None:
            scope["FEL_CACHE_DRILL"] = "1"
            cmd.append(str(seed))
        print("Testing", name, scale, days, "days", flush=True)
        previous = checkpoint.stat().st_mtime_ns if checkpoint.exists() else None
        with log.open("w", encoding="utf-8") as output:
            result = subprocess.run(cmd, stdout=output, stderr=subprocess.STDOUT, env=scope)
        text = log.read_text(encoding="utf-8")
        messages = [line for line in text.splitlines() if line.startswith("Individual progress samples")]
        ok = (result.returncode == 0 and "Automatic vehicle removal off." in text
              and "removals 0." in text and "Restart checkpoint " in text and archive.is_file()
              and len(messages) == 1 and re.search(r", 0 ≥300s, 0 ≥600s, 0 active,", messages[0])
              and f"Hourly audits {days * 24} " in text)
        print(name, "PASS" if ok else "REVIEW", *(messages or [log]), flush=True)
        if not ok and checkpoint.exists() and checkpoint.stat().st_mtime_ns != previous:
            replay(exe, checkpoint, out / (name + "-review.log"), scope)
        return bool(ok)

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        if args.replay:
            if len({f.name for f in args.replay}) != len(args.replay):
                parser.error("checkpoint basenames must be unique")
            results = list(pool.map(
                lambda f: replay(exe, f.resolve(), out / (f.stem + "-replay.log"), env), args.replay))
        else:
            results = list(pool.map(test, [c for c in cases if not args.case or c[0] in args.case]))
    print(f"Passed {sum(results)} of {len(results)} checks")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
