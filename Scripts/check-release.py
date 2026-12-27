"""Audit a staged or read-only installed Felicity release, without opening user data."""
from pathlib import Path
from functools import lru_cache
import hashlib
import os
import json
import plistlib
import re
import struct
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
app = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "Build/FeliCity.app"
contents = app / "Contents"
assets = contents / "Resources"
source = root / "Sources/Felicity/Resources"
built = assets / "Felicity_Felicity.bundle/Contents/Resources/Resources"
samples = {"Southbank", "Academy", "Confluence", "Signals", "Courtyard", "EastShoal", "Skyport", "Expressway", "Interchange", "Turnout"}
workshops = ("01-Junction", "02-Turbine", "03-BRT", "04-SkyBRT",
             "05-Courts", "06-Street", "07-Airport", "08-Diamond")


def check(ok, message):
    if not ok:
        raise SystemExit(message)


@lru_cache(maxsize=1)
def archive_checker():
    # Only 1.2 has many logical pages per physical frame. Use the actual
    # bounded decoder instead of duplicating the Zstd/group parser in Python.
    build = ["xcrun", "swift", "build", "-c", "release", "--package-path", str(root)]
    subprocess.run(build + ["--product", "felicity-check"], check=True)
    folder = subprocess.check_output(build + ["--show-bin-path"], text=True).strip()
    return Path(folder) / "felicity-check"


def audit_world(path):
    digest = hashlib.sha256()
    with path.open("rb") as file:
        header = file.read(32)
        check(header[:8] == b"FELICITY" and len(header) == 32, path)
        major, minor = struct.unpack_from("<HH", header, 8)
        check(major == 1 and minor <= 2, f"Unknown envelope in {path}")
        if minor == 2:
            subprocess.run([archive_checker(), "--archive", path], check=True)
            return
        digest.update(header)
        count = struct.unpack_from("<I", header, 12)[0]
        check(0 < count <= 131072, path)
        for _ in range(count):
            part = file.read(24)
            check(len(part) == 24 and part[:4] != b"TILE", f"Invalid part or obsolete area record in {path}")
            size = struct.unpack_from("<I", part, 16)[0]
            check(0 < size <= 1 << 20, path)
            payload = file.read(size)
            check(len(payload) == size, path)
            digest.update(part)
            digest.update(payload)
        check(file.read(32) == digest.digest() and not file.read(1), f"Archive digest failed for {path}")
    print(f"{path.name} • {count} parts • SHA-256 verified • unrestricted map")


info = plistlib.loads((contents / "Info.plist").read_bytes())
program = contents / "MacOS/FeliCity"
release = dict(line.split("=", 1) for line in (root / "Scripts/version.conf").read_text().splitlines() if line)
channel=info.get("FelicityChannel")
expected=os.getenv("FELICITY_EXPECT_CHANNEL")
check(channel in {"local","community","developerID"} and (expected is None or expected==channel),"Unexpected player channel")
title="Community City" if channel=="community" else "FeliCity"
output = root / "Build"
playtest = output / ("Release-" + release["version"])
if app.resolve().parent == playtest:
    output = playtest
record = output / f".{title}.build"
expected_build = os.getenv("FELICITY_EXPECT_BUILD")
if expected_build is None:
    expected_build = record.read_text().strip() if record.is_file() else release["build"]
check(info["CFBundleShortVersionString"] == release["version"] and
      info["CFBundleVersion"] == expected_build and int(expected_build) >= int(release["build"]), "Version mismatch")
identifier="city.felicity.mac.community" if channel=="community" else "city.felicity.mac"
check(info["CFBundleExecutable"]=="FeliCity" and all(info[k]==title for k in ("CFBundleName","CFBundleDisplayName")), "App name mismatch")
check(info["LSMinimumSystemVersion"] == "27.0", "Minimum OS mismatch")
check(subprocess.check_output(["lipo", "-archs", str(program)], text=True).strip() == "arm64", "Architecture mismatch")
print(f"{title} · {channel} · {info['CFBundleShortVersionString']} • build {info['CFBundleVersion']} • arm64")
check(info["CFBundleIdentifier"] == identifier, "App identifier mismatch")
declarations = info["UTImportedTypeDeclarations" if channel=="community" else "UTExportedTypeDeclarations"]
city_type = "city.felicity.save"
check(any(d.get("UTTypeIdentifier")==city_type and "public.data" in d.get("UTTypeConformsTo", [])
          and d["UTTypeTagSpecification"]["public.filename-extension"]==["fel"]
          for d in declarations), "Missing city type declaration")
check(any(d.get("LSItemContentTypes")==[city_type] and d.get("CFBundleTypeRole")=="Editor"
          for d in info["CFBundleDocumentTypes"]), "Missing Finder document handler")
for locale, label in [("en", "Saved City"), ("zh-Hans", "城市存档")]:
    translations = plistlib.loads((assets / (locale + ".lproj") / "InfoPlist.strings").read_bytes())
    check(translations[city_type]==label and translations["Saved City"]==label, "Missing localized city type")
subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
signature = subprocess.check_output(["codesign", "-dv", "--verbose=4", str(app)], stderr=subprocess.STDOUT, text=True)
signing_id = release["adhoc_id"] if channel == "local" else identifier
check(f"Identifier={signing_id}" in signature.splitlines(), "Code signing identifier mismatch")
if channel == "local":
    check("Signature=adhoc" in signature.splitlines(), "Expected a local ad hoc signature")
    check(re.fullmatch(r"https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9_.-]+", signing_id),
          "Expected a single GitHub repository URL as the ad hoc identifier")
check(re.search(r"\bflags=0x[0-9a-fA-F]+\([^)]*\bruntime\b", signature), "Hardened Runtime is missing")
entitlements = subprocess.check_output(["codesign", "-d", "--entitlements", "-", str(app)], stderr=subprocess.DEVNULL)
check(not entitlements or not plistlib.loads(entitlements), "Unexpected player entitlements")
symbols = subprocess.check_output(["nm", "-gU", str(program)], text=True)
check(all(line.endswith(" __mh_execute_header") for line in symbols.splitlines() if line.strip()), "Unexpected exported symbols")
image = program.read_bytes()
if channel == "local":
    # Check the actual signature range, including the repository path.
    commands = subprocess.check_output(["otool", "-l", str(program)], text=True)
    match = re.search(r"cmd LC_CODE_SIGNATURE\s+cmdsize \d+\s+dataoff (\d+)\s+datasize (\d+)", commands)
    check(match is not None, "Missing Mach-O signature range")
    start, size = map(int, match.groups())
    check(signing_id.encode() in image[start:start+size], "Signing identifier missing from signature")
    url = signing_id.encode()
    check(url not in image[:start] and url not in image[start+size:], "Local URL outside signature")
    check(signing_id not in str(info), "Local URL in Info.plist")
    check(not any(url in p.read_bytes() for p in assets.rglob("*") if p.is_file()),
          "Local URL in player resources")
    print(f"Verified ad hoc identifier {signing_id}")
launch = (root / "Sources/Felicity/Launch.swift").read_bytes()
development = set(re.findall(rb'"(--[a-z][a-z0-9-]*)"', launch)) - {b"--check-install"}
development.update({b"--playtest", b"FEL_ROUTE_STATS", b"FEL_ROUTE_VERIFY", b"FEL_RESTART_CHECKPOINT"})
for marker in sorted(development | {str(root).encode()}):
    check(marker not in image, f"Development marker in player: {marker!r}")
check(not any(f.suffix in {".swift", ".dSYM", ".swiftmodule", ".cpp", ".o", ".h", ".a", ".map", ".lldbinit"} for f in app.rglob("*")), "Development file in player")
print("Strict signature • hardened runtime • no entitlement exceptions or public game symbols")
library = assets / "World41.metallib"
check([f for f in app.rglob("*") if f.suffix in {".air", ".metal", ".metallib"}] == [library], "Expected one offline library")
check(library.read_bytes()[:4] == b"MTLB", "Invalid Metal library")
expected_worlds = {built / "Examples" / (name + ".fel") for name in samples}
expected_worlds.update(built / "Practice" / (name + ".fel") for name in workshops)


def world_files(path):
    return {p for p in path.rglob("*") if p.is_file() and
            (p.suffix.lower() == ".fel" or ".fel." in p.name.lower())}


check(world_files(app) == expected_worlds, "Unexpected city or backup in app")
for item in sorted(expected_worlds):
    check(item.read_bytes() == (source / item.relative_to(built)).read_bytes(), item)
    audit_world(item)
for name in workshops:
    image_file = built / "Practice" / (name + ".png")
    png = image_file.read_bytes()
    check(png.startswith(b"\x89PNG\r\n\x1a\n") and struct.unpack_from(">II", png, 16) == (512, 400),
          f"Missing or invalid game preview: {name}")
maps = sorted((source / "Maps").glob("*.json"))
presets = [json.loads(item.read_bytes()) for item in maps]
check(len(maps) == 7 and len(maps) == len(list((built / "Maps").glob("*.json"))), "Incomplete map set")
check(len({m["form"] for m in presets}) == 7 and len({m["climate"] for m in presets}) == 7, "Duplicate terrain or climate")
check({m["climate"][0] for m in presets} == set("ABCDE"), "Missing climate group")
for item in maps:
    check(item.read_bytes() == (built / "Maps" / item.name).read_bytes(), item)
for item in ("en.json", "zh-Hans.json", "Motors.mesh", "Fleet.mesh"):
    check((built / item).read_bytes() == (source / item).read_bytes(), item)
# Check the full resource manifest, including the rendered catalogue.
def content(folder,installed=False):
    return {p.relative_to(folder):hashlib.sha256(p.read_bytes()).digest() for p in folder.rglob('*')
            if p.is_file() and p.name!='.DS_Store' and (installed or p.name!='World.metal')}
manifest=content(source)
release=content(built,installed=True)
# SwiftPM copies the whole Resources directory. A log or a local export
# copied along with it would pass a byte comparison against the checkout.
allowed = {Path(name) for name in ("Convert.py", "en.json", "zh-Hans.json", "Fleet.mesh", "Motors.mesh",
                                  "CityKit.felpack", "Waterfront.felpack", "Harbour.png", "HistoryMurals.png",
                                  "FeliCity.svg", "Licenses/Zstandard.txt", "Materials/sources.json")}
allowed.update(p.relative_to(built) for p in expected_worlds)
allowed.update(Path("Practice") / (name + ".png") for name in workshops)
allowed.update(p.relative_to(source) for p in maps)
allowed.update(Path("Materials") / x["file"] for x in json.loads((source / "Materials/sources.json").read_bytes()))
allowed.update(p.relative_to(source) for p in (source / "Catalogue").glob("*.png") if not p.name.startswith("."))
check(set(manifest) == allowed, f"Unexpected or missing player assets: {sorted(map(str, set(manifest) ^ allowed))[:6]}")
if Path("Convert.pyc") in release:
    from compiled_adapter import compile_adapter
    del manifest[Path("Convert.py")]
    manifest[Path("Convert.pyc")]=hashlib.sha256(compile_adapter(source / "Convert.py")).digest()
    check(not any(p.suffix.lower() in {".py",".metal",".c",".m",".mm",".cc",".hpp",".sh",".blend"}
                  for p in app.rglob("*")), "Source file in binary-only player")
    print("Compiled Blender adapter verified against source")
different={str(x) for x in set(manifest)|set(release) if manifest.get(x)!=release.get(x)}
check(not different, f"Bundle mismatch: {sorted(different)[:6]}")
contracts = assets / "Felicity_FelicityContracts.bundle/Contents"
expected_files = {contents / "Info.plist", contents / "_CodeSignature/CodeResources", program, library,
                  assets / "Felicity.icns", assets / "en.lproj/InfoPlist.strings", assets / "zh-Hans.lproj/InfoPlist.strings",
                  assets / "Felicity_Felicity.bundle/Contents/Info.plist", contracts / "Info.plist"}
expected_files.update(built / item for item in manifest)
for name in ("en", "zh-Hans", "bollard", "budgets", "frame", "tick"):
    spec = contracts / "Resources/Specs" / (name + ".json")
    check(spec.read_bytes() == (root / "Sources/FelicityContracts/Specs" / spec.name).read_bytes(), spec)
    expected_files.add(spec)
actual_files = set()
for item in app.rglob("*"):
    check(not item.is_symlink(), f"Unexpected link in app: {item}")
    if not item.is_dir():
        actual_files.add(item)
check(actual_files == expected_files, f"Unexpected or missing bundle files: {sorted(actual_files ^ expected_files)[:6]}")
print(f"{len(manifest)} resources byte-verified • no stale thumbnail or archived private world")
if len(sys.argv) > 2:
    volume = Path(sys.argv[2])
    check(channel != "community" and app == volume / "FeliCity.app", "Unexpected app in project installer")
    check(Path("Convert.pyc") in release, "Expected a binary-only installer")
    check(os.readlink(volume / "Applications") == "/Applications", "Wrong Applications link")
    # HFS+ may add filesystem metadata while creating the disk image.
    entries = {p.name for p in volume.iterdir()} - {".fseventsd", ".Trashes", ".Spotlight-V100", ".HFS+ Private Directory Data\r"}
    check(entries == {"FeliCity.app", "Applications"}, f"Unexpected installer contents: {entries}")
    print("Installer contains only the player and the Applications shortcut")
print(f"{len(maps)} maps • 2 language packs • fleet payloads verified • World41.metallib {hashlib.sha256(library.read_bytes()).hexdigest()}")
