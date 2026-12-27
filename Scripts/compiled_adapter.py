"""Compile the Workshop adapter for a player-only release using Blender's Python."""
from pathlib import Path
import subprocess
import sys
import tempfile


def compile_adapter(source):
    root = Path("/Applications/Blender.app/Contents/Resources")
    interpreters = list(root.glob("*/python/bin/python3.*"))
    if len(interpreters) != 1:
        raise SystemExit("Expected one bundled Python in Blender.app")
    with tempfile.TemporaryDirectory() as directory:
        binary = Path(directory) / "Convert.pyc"
        subprocess.run([str(interpreters[0]), "-I", "-B", "-c",
                        "import py_compile,sys;py_compile.compile(sys.argv[1],sys.argv[2],"
                        "'Convert.py',doraise=True,invalidation_mode=py_compile.PycInvalidationMode.CHECKED_HASH)",
                        str(source), str(binary)], check=True)
        return binary.read_bytes()


if __name__ == "__main__":
    resources = Path(sys.argv[1]).resolve()
    if not str(resources).endswith(".app/Contents/Resources/Felicity_Felicity.bundle/Contents/Resources/Resources"):
        raise SystemExit("Expected a staged player bundle")
    adapter = resources / "Convert.py"
    adapter.with_suffix(".pyc").write_bytes(compile_adapter(adapter))
    adapter.unlink()
