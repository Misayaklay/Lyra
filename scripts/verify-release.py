"""Compare GitHub release JSON from stdin with the four local Mac files."""
import hashlib
import json
from pathlib import Path
import sys

tag = sys.argv[1]
release = json.load(sys.stdin)
prefix = f"Lyra-{tag.lstrip('v')}-macOS-universal"
names = {prefix + ext for ext in (".dmg", ".zip", ".dmg.sha256")} | {"SHA256SUMS.txt"}
assets = release["assets"]
if release["tag_name"] != tag or len(assets) != 4 or {a["name"] for a in assets} != names:
    sys.exit("Unexpected tag or release files")
for a in assets:
    path = Path(a["name"])
    digest = "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()
    if a.get("state") != "uploaded" or a.get("digest") != digest or a["size"] != path.stat().st_size:
        sys.exit(f"Missing digest, incomplete upload or file mismatch: {path}")
    print(path, "OK")
