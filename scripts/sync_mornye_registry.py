"""Mirror the official unified registry, replacing only qobuz-web.

Run with MORNYE_REGISTRY_REPO=owner/public-repo, or in GitHub Actions where
GITHUB_REPOSITORY is supplied automatically. No credentials are needed.
"""

import hashlib
import json
import os
from pathlib import Path
from urllib.request import urlopen
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "mornye-registry" / "qobuz-web-public-first.sflx"
OUTPUT = ROOT / "mornye-registry" / "registry.json"
UPSTREAM = "https://raw.githubusercontent.com/mornyeapp/Mornye-Extension/main/registry-unified.json"
repo = os.environ.get("MORNYE_REGISTRY_REPO") or os.environ.get("GITHUB_REPOSITORY", "")
if not repo or repo.count("/") != 1 or not all(part.replace("-", "").replace("_", "").isalnum() for part in repo.split("/")):
    raise SystemExit("Set MORNYE_REGISTRY_REPO to owner/public-repo")

with urlopen(UPSTREAM, timeout=30) as response:
    registry = json.load(response)
with ZipFile(PACKAGE) as archive:
    manifest = json.loads(archive.read("manifest.json"))
digest = hashlib.sha256(PACKAGE.read_bytes()).hexdigest()
matches = [entry for entry in registry["extensions"] if entry.get("id") == "qobuz-web"]
if len(matches) != 1:
    raise SystemExit("Expected exactly one upstream qobuz-web entry")
entry = matches[0]
entry["version"] = manifest["version"]
entry["download_url"] = f"https://raw.githubusercontent.com/{repo}/main/mornye-registry/{PACKAGE.name}"
entry["sha256"] = digest
entry["description"] = "Qobuz with public search and album/track metadata first when a custom download endpoint is configured."
entry["updated_at"] = "2026-12-05T00:00:00Z"
OUTPUT.write_text(json.dumps(registry, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"Wrote {OUTPUT}: {len(registry['extensions'])} extensions; qobuz-web {entry['version']} {digest}")
