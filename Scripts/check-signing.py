"""Fail before any release work if the requested Developer ID is unavailable."""
import os
import re
import subprocess


def check_signing(identity, team):
    if not identity.strip() or identity == "-":
        raise SystemExit("Set FELICITY_SIGN_IDENTITY to a Developer ID Application name or certificate hash")
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        raise SystemExit("Set FELICITY_TEAM_ID to the ten-character developer team ID")
    local = subprocess.check_output(
        ["/usr/bin/security", "find-identity", "-v", "-p", "codesigning"], text=True)
    matches = []
    for digest, name in re.findall(r'\b([0-9a-fA-F]{40})\s+"([^"]+)"', local):
        if name.startswith("Developer ID Application: ") and name.endswith(f"({team})"):
            if identity.lower() == digest.lower() or identity in name:
                matches.append(digest)
    if len(set(matches)) != 1:
        raise SystemExit("Expected one valid Developer ID Application identity for the selected team")


if __name__ == "__main__":
    check_signing(os.getenv("FELICITY_SIGN_IDENTITY", ""), os.getenv("FELICITY_TEAM_ID", ""))
