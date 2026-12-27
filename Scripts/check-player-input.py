"""Exercise the signed player's exact-file checks with disposable city copies."""
import argparse
from pathlib import Path
import subprocess
import tempfile


def check(executable, path, accepted):
    result = subprocess.run([str(executable), "--check-install", str(path)],
                            capture_output=True, text=True, timeout=90)
    opened = "Player opened " in result.stdout
    # A crash, timeout, broken installation or missing GPU is never evidence
    # that a malformed file was rejected by the city loader.
    if ("Player installation verified" not in result.stdout or
            result.returncode != (0 if accepted else 1) or opened != accepted):
        raise RuntimeError(f"{path.name} exited {result.returncode}\n"
                           f"{result.stdout[-500:]}\n{result.stderr[-500:]}")
    print(path.name, "opened" if opened else "rejected", flush=True)


def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", nargs="?", type=Path, default=root / "Build/FeliCity.app")
    exe = parser.parse_args().app.resolve() / "Contents/MacOS/FeliCity"
    source = root / "Sources/Felicity/Resources/Examples/Turnout.fel"
    original = source.read_bytes()
    with tempfile.TemporaryDirectory(prefix="felicity-input-") as name:
        folder = Path(name)
        cases = {
            "Empty.fel": b"",
            "Header.fel": original[:31],
            "Truncated.fel": original[:-1],
            "Checksum.fel": original[:-1] + bytes([original[-1] ^ 1]),
            "Trailing.fel": original + b"x",
            "Wrong.ext": original,
            "Missing.fel": None,
            "城市 试验（重开）.FEL": original,
        }
        for leaf, data in cases.items():
            path = folder / leaf
            if data is not None:
                path.write_bytes(data)
            check(exe, path, data == original and path.suffix.lower() == ".fel")
        for leaf, expected in cases.items():
            path = folder / leaf
            actual = path.read_bytes() if path.exists() else None
            if actual != expected:
                raise RuntimeError(f"The player modified {leaf}")
    if source.read_bytes() != original:
        raise RuntimeError("Bundled source city changed")
    print("All seven invalid inputs and the valid city verified. No files changed.")


if __name__ == "__main__":
    main()
