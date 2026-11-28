"""Build the two assets required for a GitHub Release."""

import hashlib
import json
import re
import urllib.request
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


root = Path(__file__).resolve().parent
package = root / "package"
files = package / "NNLoaderFiles"
runtime = files / "Runtime"
dependency = files / "UE4SS_v4.0.0.zip"
dependency_hash = "251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45"
version = (runtime / "version.txt").read_text(encoding="utf-8").strip()
lua_source = (runtime / "Scripts/loader.lua").read_text(encoding="utf-8")
if not re.fullmatch(r"[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}", version) or f'local version = "{version}"' not in lua_source:
    raise SystemExit("Runtime/version.txt and loader.lua must agree.")

if not dependency.is_file():
    url = "https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/" + dependency.name
    with urllib.request.urlopen(url, timeout=60) as response:
        payload = response.read(10 * 1024 * 1024)
    if hashlib.sha256(payload).hexdigest() != dependency_hash:
        raise SystemExit("UE4SS download failed verification.")
    dependency.write_bytes(payload)
elif hashlib.sha256(dependency.read_bytes()).hexdigest() != dependency_hash:
    raise SystemExit("Bundled UE4SS archive failed verification.")

archive = root / f"NN-Mod-Loader-{version}.zip"
with ZipFile(archive, "w", ZIP_DEFLATED) as output:
    for path in sorted(package.rglob("*")):
        if path.is_file():
            output.write(path, path.relative_to(package).as_posix())

manifest = {
    "version": version,
    "sha256": hashlib.sha256(archive.read_bytes()).hexdigest(),
    "size": archive.stat().st_size,
}
manifest_path = root / "NN-Mod-Loader-update.json"
manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(archive.name)
print(manifest_path.name)
