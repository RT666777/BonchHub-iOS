"""Copy the working tree and put your own bundle ID and team into the copy.

    python3 Scripts/prepare_device.py OUTPUT BUNDLE_ID [TEAM_ID]
"""
from pathlib import Path
import re
import shutil
import subprocess
import sys

ORIGINAL = b"org.bonchhub.community"
EDITED = {".swift", ".plist", ".entitlements", ".pbxproj"}
root = Path(__file__).resolve().parents[1]


def installed_teams():
    pem = subprocess.run(["security", "find-certificate", "-a", "-c", "Apple Development", "-p"],
                         capture_output=True, text=True).stdout
    teams = set()
    for certificate in re.findall(r"-----BEGIN.*?-----END CERTIFICATE-----", pem, re.S):
        subject = subprocess.run(["openssl", "x509", "-noout", "-subject"],
                                 input=certificate, capture_output=True, text=True).stdout
        teams.update(re.findall(r"OU ?= ?([A-Z0-9]{10})\b", subject))
    return sorted(teams)


output, bundle = root / sys.argv[1], sys.argv[2]
if not re.fullmatch(r"[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9-]+)+", bundle):
    sys.exit("The bundle ID must look like com.example.bonchhub.")
if bundle.encode() == ORIGINAL:
    sys.exit("Use your own bundle ID, not the one from the repository.")
teams = sys.argv[3:4] or installed_teams()
if not teams:
    sys.exit("TODO  Sign in to Xcode (Settings, Accounts), then Manage Certificates, +, Apple Development.")
if len(teams) > 1:
    sys.exit("Several teams found, pass one of them as TEAM_ID: " + ", ".join(teams))
if not re.fullmatch(r"[A-Z0-9]{10}", teams[0]):
    sys.exit("TEAM_ID must be 10 capital letters and digits.")

listing = subprocess.check_output(
    ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=root)
names = {n for n in listing.decode().split("\0") if n and (root / n).is_file()}
if (root / "Configuration/Local.xcconfig").is_file():
    names.add("Configuration/Local.xcconfig")

marker = output / ".bonchhub-device-copy"
if output.exists() and any(output.iterdir()) and not marker.exists():
    sys.exit(f"{output} is not a copy made by this script. Move it away first.")
output.mkdir(parents=True, exist_ok=True)
marker.touch()

for old in output.rglob("*"):
    if old.is_file() and old != marker and old.relative_to(output).as_posix() not in names:
        if "xcuserdata" not in old.parts:
            old.unlink()

for name in sorted(names):
    source, target = root / name, output / name
    data = source.read_bytes()
    if source.suffix in EDITED:
        data = data.replace(ORIGINAL, bundle.encode())
    if source.suffix == ".pbxproj":
        data = data.replace(b'DEVELOPMENT_TEAM = "";', f"DEVELOPMENT_TEAM = {teams[0]};".encode())
    # Untouched files keep their dates, so the next build stays incremental.
    if not target.exists() or target.read_bytes() != data:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        shutil.copymode(source, target)
print(f"Prepared {output.relative_to(root)} for {bundle}.")
