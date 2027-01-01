"""Stage a clean NSIS payload from a release archive and an npm ci + build desktop."""
import argparse
import hashlib
import json
import shutil
import tarfile
import zipfile
from pathlib import Path

# Pinned Python 3.14 Windows x64 embeddable package.
RUNTIME_SHA256 = "52b9775fe08eb7344068fb2ea161482cd78fdccbbe921603271cd60aaaec5964"


def stage(archive, desktop, python_zip, output):
    here = Path(__file__).resolve().parent
    if hashlib.sha256(python_zip.read_bytes()).hexdigest() != RUNTIME_SHA256:
        raise ValueError("Unexpected embedded Python archive")
    expected = archive.with_suffix(archive.suffix + ".sha256").read_text().split()[0]
    if hashlib.sha256(archive.read_bytes()).hexdigest() != expected:
        raise ValueError("Release archive checksum mismatch")
    payload = output / "payload"
    payload.mkdir(parents=True, exist_ok=False)
    desk = payload / "client/desktop"
    with tarfile.open(archive) as package:
        for item in package:
            if not item.isfile():
                continue
            relative = Path(item.name).relative_to("rovin-0.1.4-beta")
            if not (payload / relative).resolve().is_relative_to(payload.resolve()):
                raise ValueError(item.name)
            if relative.parts[0] in ("core", "server") or str(relative) in ("rovin.py", "LICENSE", "THIRD_PARTY.md"):
                dest = payload / relative
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(package.extractfile(item).read())
    if not (payload / "core/templates/en/AGENTS.md").is_file():
        raise ValueError("Missing language templates")
    for directory in ("dist", "assets", "node_modules/electron/dist"):
        shutil.copytree(desktop / directory, desk / directory)
    for file in [desktop / "app.ico", desktop / "package.json", *desktop.glob("*.cjs")]:
        if file.name != "acceptance.cjs" and not file.name.endswith(".test.cjs"):
            shutil.copyfile(file, desk / file.name)
    packages = json.loads((desktop / "package-lock.json").read_text("utf-8"))["packages"]
    for name, meta in packages.items():
        if not name or meta.get("dev") or not (desktop / name).is_dir():
            continue
        if not name.startswith("node_modules/") or ".." in Path(name).parts:
            raise ValueError(name)
        shutil.copytree(desktop / name, desk / name, ignore=shutil.ignore_patterns("node_modules"), dirs_exist_ok=True)
    with zipfile.ZipFile(python_zip) as runtime:
        runtime.extractall(payload / "python")
    (payload / "python/python314._pth").write_text("python314.zip\n.\n..\n")
    shutil.copyfile(here / "launcher.py", payload / "launcher.py")
    shutil.copyfile(here / "setup.nsi", output / "setup.nsi")
    with (output / "remove.nsh").open("w", encoding="utf-8-sig") as out:
        for file in sorted(payload.rglob("*"), key=lambda x: -len(x.parts)):
            rel = str(file.relative_to(payload)).replace("$", "$$")
            command = "RMDir" if file.is_dir() else "Delete"
            print(f'{command} "$INSTDIR\\app\\{rel}"', file=out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("archive", "desktop", "python_zip", "output"):
        parser.add_argument(arg, type=Path)
    stage(**vars(parser.parse_args()))
