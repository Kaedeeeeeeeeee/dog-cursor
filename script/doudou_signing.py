"""Resolve the expected Apple team locally, without committing personal signing data."""
import argparse
import os
from pathlib import Path
import re
import subprocess


TEAM_FILE = Path(__file__).resolve().parents[1] / ".doudou-team.local"


def team_id(*, optional=False):
    team = os.environ.get("DOUDOU_TEAM_ID")
    if team is None:
        team = TEAM_FILE.read_text().strip() if TEAM_FILE.is_file() else ""
    if not team and optional:
        return None
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        raise SystemExit("Set DOUDOU_TEAM_ID or put the 10-character team ID in .doudou-team.local")
    return team


def identity(prefix, team, *, optional=False):
    policy = "codesigning" if prefix == "Developer ID Application" else "basic"
    listing = subprocess.check_output(["security", "find-identity", "-v", "-p", policy], text=True)
    matches = [line.split()[1] for line in listing.splitlines()
               if f'"{prefix}: ' in line and f'({team})"' in line]
    if not matches and optional:
        return "-"
    if len(matches) != 1:
        raise SystemExit(f"Expected one valid {prefix} identity for the configured team, found {len(matches)}")
    return matches[0]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--optional", action="store_true", help="Allow ad hoc signing for a local preview")
    args = parser.parse_args()
    team = team_id(optional=args.optional)
    print(identity("Developer ID Application", team, optional=args.optional) if team else "-")
