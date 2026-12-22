"""Check that sources have no comments and that documentation links work."""
from pathlib import Path
import json
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
listing = subprocess.check_output(
    ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=root)
names = [n for n in listing.decode().split("\0") if n and (root / n).is_file()]
own = [n for n in names if not n.startswith("Packages/")]


def comment_lines(text, swift):
    """Return line numbers of comments, skipping string literals."""
    found, i, n = [], 0, len(text)
    stack = []
    while i < n:
        if stack and stack[-1][0] == "string":
            _, quote, hashes = stack[-1]
            if text.startswith(quote + "#" * hashes, i):
                i += len(quote) + hashes
                stack.pop()
            elif text.startswith("\\" + "#" * hashes, i):
                i += 1 + hashes
                if swift and text.startswith("(", i):
                    stack.append(["code", 1])
                i += 1
            elif text[i] == "\n" and quote == '"':
                stack.pop()
                i += 1
            else:
                i += 1
            continue
        if text.startswith("//", i):
            found.append(text.count("\n", 0, i) + 1)
            end = text.find("\n", i)
            i = n if end < 0 else end
            continue
        if text.startswith("/*", i):
            found.append(text.count("\n", 0, i) + 1)
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            continue
        opening = re.compile(r'(#*)("""|")').match(text, i) if swift else re.compile(r'()(")').match(text, i)
        if opening:
            stack.append(["string", opening[2], len(opening[1])])
            i = opening.end()
            continue
        if stack:
            if text[i] == "(":
                stack[-1][1] += 1
            elif text[i] == ")":
                stack[-1][1] -= 1
                if stack[-1][1] == 0:
                    stack.pop()
        i += 1
    return found


problems = []
for name in own:
    if name.endswith((".swift", ".metal", ".h")):
        lines = comment_lines((root / name).read_text(), name.endswith(".swift"))
        problems += [f"{name}:{line}: remove the comment" for line in lines]

documents = [n for n in own if n.endswith(".md")]
synchronised = ("BonchHub/", "widgetspbgut/", "WatchOSWidget Watch App/", "WatchOSWidgetExtension/")
problems += [f"{n}: move it to Documentation, Xcode would copy it into the app"
             for n in documents if n.startswith(synchronised)]
for name in documents:
    text = (root / name).read_text()
    targets = re.findall(r"\]\(([^)\s]+)\)", text) + re.findall(r'(?:src|srcset|href)="([^"]+)"', text)
    for target in targets:
        if re.match(r"[a-z]+:|#", target):
            continue
        if not (root / name).parent.joinpath(target.split("#")[0]).exists():
            problems.append(f"{name}: broken link {target}")

catalog = json.loads((root / "BonchHub/Search/SearchCatalog.json").read_text())["entries"]
routes = {e["link"].split("://", 1)[1].split("?")[0] for e in catalog if e.get("link")}
table = (root / "Documentation/Features.md").read_text()
for route in re.findall(r"^\| [^|]+ \| `([a-z/-]+)` \|", table, re.M):
    if route not in routes:
        problems.append(f"Documentation/Features.md: unknown route {route}")

if problems:
    sys.exit("\n".join(problems))
print(f"Checked {len(own)} paths and {len(documents)} documents.")
