"""Export the bilingual public page and only the media referenced by that page."""
from pathlib import Path
import re
import tempfile
import zipfile

if not __debug__:
    raise SystemExit("The public page requires validation. Run Python without -O.")

root = Path(__file__).resolve().parents[1]
build = root / "Build"
build.mkdir(exist_ok=True)
out = build / "GitHub-Home"
version = dict(line.split("=", 1) for line in (root / "Scripts/version.conf").read_text().splitlines())["version"]
text = (root / "README.md").read_text()
files = {}
logos = {
    "media/FeliCity.svg": root / "Sources/Felicity/Resources/FeliCity.svg",
    "media/FeliCity-holiday.png": root / "Docs/Showcase/FeliCity-holiday.png",
}
for item in re.findall(r'(?:src="|!\[[^\]\n]*\]\()([^")]+)', text):
    src = (root / item).resolve()
    assert src.parent in (root / "Docs/Showcase", root / "Sources/Felicity/Resources")
    dst = "media/" + src.name
    assert src.suffix == ".jpg" or src == logos.get(dst)
    assert dst not in files
    files[dst] = src.read_bytes()
    text = text.replace(item, dst)


def repository_link(match):
    # Keep source and guide links usable when only the README and media are exported.
    opening, target = match.groups()
    path = (root / target.split("#", 1)[0]).resolve()
    assert path.relative_to(root).parts[0] in {"Docs", "Sources", "Scripts", "Tests", "Package.swift", "LICENSE"}
    assert path.exists(), target
    kind = "tree" if path.is_dir() else "blob"
    return f"{opening}https://github.com/ipseitylab/felicity/{kind}/main/{target}"


text = re.sub(r'(href="|\]\()(?!https?://|#|media/)([^")\n]+)', repository_link, text)
assert f"FeliCity {version}" in text and f"FeliCity-{version}-arm64.dmg" in text
assert not re.search(r"试玩|playtest|source-only|Reports/|file://|\.swiftpm/|<script", text, re.I)
files["README.md"] = text.encode()
index = f"""# FeliCity {version} · Screenshots / 实机画面

[Project home / 项目主页](../README.md)

- [Empty valley / 空白河谷](first-morning.jpg) · [Alder City / 桤木市](alder.jpg)
- [Main menu / 主菜单](main-menu.jpg) · [Explore Cities / 探索城市](explore.jpg)
- [Interchange preview / 立交预览](interchange.jpg) · [BRT / 快速公交](brt-platform.jpg) · [Last train / 末班车](last-train.jpg)
- [Apron / 停机坪](apron.jpg) · [Container terminal / 集装箱码头](container-port.jpg)
- [Day / 白天](street-day.jpg) · [Night / 夜晚](street-night.jpg) · [Autumn / 秋天](autumn.jpg) · [Winter / 冬天](winter.jpg)
"""
assert {"media/" + name for name in re.findall(r"\]\(([\w-]+\.jpg)\)", index)} == {p for p in files if p.endswith(".jpg")}
files["media/README.md"] = index.encode()
assert all(b"/Users/" not in data and b"/var/folders/" not in data for data in files.values())
assert not out.is_symlink() and not any(p.is_symlink() for p in out.rglob("*"))
# A seasonal swap may leave an unmodified copy of the previous logo.
stale = {p.relative_to(out).as_posix() for p in out.rglob("*") if p.is_file() and p.name != ".DS_Store"} - set(files)
assert all(name in logos and (out / name).read_bytes() == logos[name].read_bytes() for name in stale)
(out / "media").mkdir(exist_ok=True, parents=True)
with tempfile.TemporaryDirectory(dir=build) as folder:
    archive = Path(folder) / "FeliCity-GitHub-Homepage.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name, data in sorted(files.items()):
            (out / name).write_bytes(data)
            z.writestr(name, data)
    with zipfile.ZipFile(archive) as z:
        assert set(z.namelist()) == set(files) and all(z.read(n) == files[n] for n in files)
    for name in stale:
        (out / name).unlink()
    archive.replace(build / archive.name)
print("Verified", len(files), "public files for FeliCity", version)
