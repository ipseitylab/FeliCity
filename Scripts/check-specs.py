"""Fail if the architecture tables, resource declarations, or local links drift."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
specs = root / "Sources/FelicityContracts/Specs"


def read(name):
    return json.loads((specs / f"{name}.json").read_text(encoding="utf-8"))


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def rows(name):
    for line in (root / "Docs" / name).read_text(encoding="utf-8").splitlines():
        if line.startswith("|"):
            yield [c.strip() for c in line.split("|")[1:-1]]


links = 0
guides = {root / "README.md", *(root / "Docs").glob("*.md")}
for folder in ("Art", "Docs", "Fixtures", "Scripts", "Shaders", "Sources", "Tests"):
    guides.add(root / folder / "README.md")
    guides.update((root / folder).rglob("README.md"))
for file in sorted(guides):
    text = file.read_text(encoding="utf-8")
    require(text.count("```") % 2 == 0, f"Unclosed code block in {file.name}")
    for target in re.findall(r"\]\(([^)]+)\)", text):
        if "://" not in target:
            require((file.parent / target.split("#")[0]).exists(), f"{file.name}: missing {target}")
            links += 1

for name, doc in [("tick", "05-Numerics.md"), ("frame", "02-Metal.md")]:
    graph = read(name)
    actual = [r[0] for r in rows(doc) if r and r[0].startswith("S" if name == "tick" else "R") and re.fullmatch(r"[RS]\d\d", r[0])]
    require(actual == [p["id"] for p in graph["passes"]], f"{name} labels drifted")
    require("snapshot" in graph["exports" if name == "tick" else "inputs"], "Snapshot link broken")

classes = ["citizen", "vehicle", "tree", "prop", "low", "medium", "high", "landmark", "network", "decal"]
numbers = [[int(x) for x in r[1:]] for r in rows("04-Creators.md") if len(r) == 8 and r[1].isdigit()]
budgets = read("budgets")
require(len(numbers) == len(classes) == len(budgets), "Asset budget coverage")
for name, row in zip(classes, numbers):
    budget = budgets[name]
    require(row == budget["triangles"] + [budget[k] for k in ("bones", "materials", "textureKiB")],
            f"Asset cap mismatch: {name}")

pools = [(int(r[1]), int(r[2])) for r in rows("01-World.md")
         if len(r) == 4 and r[1].isdigit() and r[2].isdigit()]
require(len(pools) == 9 and sum(x for x, _ in pools) == 64, "Invalid memory partition")
require(all(mib == share * 192 for share, mib in pools), "12 GiB profile mismatch")
print(f"Docs OK | {links} local links | {sum(len(read(name)['passes']) for name in ('tick','frame'))} graph nodes | {len(pools)} pools | {len(numbers)} asset classes")
