"""Read release metadata only. Never fetch the installers themselves."""
import json
import subprocess

API = "https://api.github.com/repos/Misayaklay/Lyra/releases"


def releases():
    page = 1
    while True:
        batch = json.loads(subprocess.check_output([
            "curl", "--max-time", "25", "-fsSL", f"{API}?per_page=100&page={page}"
        ]))
        yield from batch
        if len(batch) < 100:
            return
        page += 1


def counts(release):
    version = release["tag_name"].lstrip("v")
    assets = {a["name"]: a["download_count"] for a in release["assets"]}
    names = [f"Lyra-{version}-macOS-universal.{ext}" for ext in ("dmg", "zip")]
    if not any(n in assets for n in names):
        return None
    return tuple(assets.get(n, 0) for n in names)


if __name__ == "__main__":
    print(f"{'Release':12} {'DMG':>8} {'ZIP':>8} {'Total':>8}")
    dmg = zip_count = 0
    for release in releases():
        if release["draft"] or release["prerelease"]:
            continue
        row = counts(release)
        if row is None:
            continue
        a, b = row
        print(f"{release['tag_name']:12} {a:8} {b:8} {a+b:8}")
        dmg += a
        zip_count += b
    print(f"{'All':12} {dmg:8} {zip_count:8} {dmg+zip_count:8}")
    print("Raw installer downloads, including repeats and automation. Not unique users.")
