"""Check the tracked tree before building or sharing it. Uses Python 3."""
import json
from pathlib import Path
import plistlib
import re
import subprocess

root = Path(__file__).resolve().parents[1]
files = subprocess.check_output(["git", "ls-files", "-z"], cwd=root).decode().split("\0")
issues = []
for name in filter(None, files):
    path = root / name
    if path.is_symlink() or not path.is_file():
        issues.append(name)
        continue
    if re.search(r"xcuserdata|\.p8$|\.p12$|\.pem$|\.mobileprovision$|\.env$|\.rdb$|Local\.xcconfig$|/Admin|/RoleManagement|/Debug/", name):
        issues.append(name)
    if path.suffix in {".swift", ".plist", ".json", ".pbxproj", ".xcconfig", ".xcscheme", ".entitlements"}:
        text = path.read_text()
        if re.search(r'(?i)admin/|admin-|_admin_|AdminSection|AdminStarosta|RoleManagement|X-API-Key|apiKey\s*=|/Users/[^/]+/Projects|DEVELOPMENT_TEAM\s*=\s*[A-Z0-9]{10}', text):
            issues.append(name)
        if path.suffix == ".json":
            json.loads(text)
        if path.suffix == ".entitlements":
            assert plistlib.loads(path.read_bytes()) == {"com.apple.security.application-groups": ["group.org.bonchhub.community"]}
assert not issues, issues
assert "https:/$()/demo.invalid" in (root / "Configuration/Demo.xcconfig").read_text()
app = root / "BonchHub"
assert plistlib.loads((app / "Info.plist").read_bytes())["ServiceURL"] == "$(SERVICE_URL)"
entries = json.loads((app / "Search/SearchCatalog.json").read_text())["entries"]
assert all(e.get("availability") != "admin" for e in entries)
assert any(e.get("link") == "bonchhub-demo://menu/navigator" for e in entries)
for campus in ("m61", "b22"):
    places = json.loads((app / f"Navigator/Resources/{campus}_places.json").read_text())["places"]
    assert any(p.get("contacts") and p.get("people") for p in places)
print(f"Validated {len(files)-1} paths, {len(entries)} search entries and two campus directories.")
