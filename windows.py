"""Windows Steam discovery, local build and launch."""
import ctypes
import hashlib
import msvcrt
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import winreg

import winpack

EXPECTED = {
    "Slotbound.exe": "2650c2ed3d4ce224d446ef2b6336d239b4421133232154e5e93e568464604cca",
    "Slotbound.dat": "6f41c59a62f0c9968508a1ab9582b50a7a8b388fc39a5addd04cb97e463eecb1",
}


def discover():
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
        steam = Path(winreg.QueryValueEx(key, "SteamPath")[0])
    config = steam / "steamapps/libraryfolders.vdf"
    libraries = [steam]
    if config.exists():
        paths = re.findall(r'"path"\s+"([^"]+)"', config.read_text(encoding="utf-8"))
        libraries.extend(Path(path.replace("\\\\", "\\")) for path in paths)
    for library in libraries:
        game = library / "steamapps/common/Slotbound"
        if (game / "Slotbound.exe").is_file():
            return game
    raise RuntimeError("Install Slotbound in Steam or pass --steam-app with the game folder.")


def build(source, parent, modded_files, version):
    original = {}
    for name, checksum in EXPECTED.items():
        data = (source / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != checksum:
            raise ValueError("Requires unmodified Windows Steam build 27012123. Verify files in Steam.")
        original[name] = data
    target = parent / ("27012123-" + version)
    executable = original["Slotbound.exe"]
    package = original["Slotbound.dat"]
    if target.exists():
        if (target / "Slotbound.exe").read_bytes() != executable or (
            hashlib.sha256((target / "Slotbound.dat").read_bytes()).hexdigest()
            != (target / "package.sha256").read_text()
        ):
            raise ValueError(f"Damaged cache. Close the game and move {target} aside.")
        return target
    key, entries = winpack.unpack(executable, package)
    changed = modded_files(source, dict(entries))
    rebuilt = winpack.repack(package, key, changed)
    if winpack.unpack(executable, rebuilt)[1] != changed:
        raise ValueError("Windows package verification failed")
    with tempfile.TemporaryDirectory(dir=parent) as temporary:
        staging = Path(temporary) / "game"
        shutil.copytree(source, staging, ignore=shutil.ignore_patterns("Slotbound.dat", "*.orig"))
        (staging / "Slotbound.dat").write_bytes(rebuilt)
        (staging / "package.sha256").write_text(hashlib.sha256(rebuilt).hexdigest())
        staging.rename(target)
    return target


def run(args, modded_files, version, backup_profile):
    parent = args.build_dir or Path(os.environ["LOCALAPPDATA"]) / "Slotbound Mod API"
    parent = parent.resolve()
    if args.steam is not None:
        if not args.steam or Path(args.steam[0]).name.lower() != "slotbound.exe":
            raise ValueError("Steam must supply the Slotbound.exe path.")
        source = Path(args.steam[0]).resolve().parent
    else:
        source = args.steam_app.resolve() if args.steam_app else discover()
    if parent.is_relative_to(source):
        raise ValueError("Choose a build directory outside the game installation.")
    parent.mkdir(parents=True, exist_ok=True)
    with (parent / "run.lock").open("a+b") as lock:
        lock.seek(0)
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            raise RuntimeError("Slotbound Mods is already running.") from None
        game = build(source, parent, modded_files, version)
        (game / "steam_appid.txt").write_text("4459590", encoding="ascii")
        print(game, flush=True)
        if args.build_only:
            return
        tasks = subprocess.check_output(["tasklist", "/FI", "IMAGENAME eq Slotbound.exe", "/NH"])
        if b"slotbound.exe" in tasks.lower():
            raise RuntimeError("Close Slotbound before starting the modded game.")
        roaming = Path(os.environ["APPDATA"])
        for base in (roaming, roaming / "LOVE"):
            backup_profile(base / "slotbound_mods", parent / "save-backups/automatic")
        environment = dict(os.environ, SteamAppId="4459590", SteamGameId="4459590")
        if args.mute:
            environment["ALSOFT_DRIVERS"] = "null"
        if getattr(sys, "frozen", False):
            ctypes.windll.kernel32.SetDllDirectoryW(None)
        extra = args.steam[1:] if args.steam else []
        with (parent / "runtime.log").open("wb") as log:
            subprocess.run([str(game / "Slotbound.exe"), *extra], cwd=game, env=environment,
                           stdout=log, stderr=subprocess.STDOUT, check=True)
