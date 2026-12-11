#!/usr/bin/env python3
"""Build and launch a separate local copy from the supported Steam installation."""
from __future__ import annotations

import argparse
import ctypes
import datetime
import hashlib
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

if os.name != "nt":
    import fcntl

try:
    from macpack import bind_package, image_digest, unpack
except ModuleNotFoundError as exc:
    if exc.name != "cryptography":
        raise
    sys.exit("The Python cryptography package is required. See README.md.")

ROOT = Path(__file__).resolve().parent
SUPPORT = Path.home() / "Library/Application Support"
STEAM_APP = SUPPORT / "Steam/steamapps/common/Slotbound/Slotbound.app"
EXE = Path("Contents/MacOS/Slotbound")
PACK = Path("Contents/Resources/Slotbound.sbpak")
MANIFEST = "src/release_integrity_manifest.bin"
BUILD_ID = "27012123"
EXPECTED = {
    EXE: "e9da91d6ae60f8a4582597899eff08e65b46083e6800589fae741982b001d2a8",
    PACK: "2d1efe7a0985b0737fbebc8799f2c0b7ca1326883e1cc86402877aece5ae8ae7",
}
MARKER = Path("Contents/Resources/slotbound-mod-build.txt")


def digest(data):
    return hashlib.sha256(data).hexdigest()


class Compiler:
    """Compile the adapter with the exact LuaJIT shipped in the local game."""

    def __init__(self, app):
        library = app / ("lua51.dll" if os.name == "nt" else "Contents/Frameworks/Lua.framework/Lua")
        self.lua = ctypes.CDLL(str(library))
        pointer, integer, string, size = ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_size_t
        signatures = {
            "luaL_newstate": (pointer, []),
            "luaL_openlibs": (None, [pointer]),
            "luaL_loadbuffer": (integer, [pointer, string, size, string]),
            "lua_pcall": (integer, [pointer, integer, integer, integer]),
            "lua_pushlstring": (None, [pointer, string, size]),
            "lua_tolstring": (pointer, [pointer, integer, ctypes.POINTER(size)]),
            "lua_settop": (None, [pointer, integer]),
            "lua_close": (None, [pointer]),
        }
        for name, (result, arguments) in signatures.items():
            method = getattr(self.lua, name)
            method.restype, method.argtypes = result, arguments
        self.state = self.lua.luaL_newstate()
        if not self.state:
            raise RuntimeError("Could not start the bundled LuaJIT compiler")
        self.lua.luaL_openlibs(self.state)

    def run(self, source, *arguments):
        lua, state = self.lua, self.state
        try:
            code = lua.luaL_loadbuffer(state, source, len(source), b"=Slotbound Mod API build")
            if code == 0:
                for argument in arguments:
                    lua.lua_pushlstring(state, argument, len(argument))
                code = lua.lua_pcall(state, len(arguments), 1, 0)
            length = ctypes.c_size_t()
            data = lua.lua_tolstring(state, -1, ctypes.byref(length))
            result = ctypes.string_at(data, length.value) if data else b""
            if code:
                raise RuntimeError(result.decode("utf-8", errors="replace"))
            return result
        finally:
            lua.lua_settop(state, 0)

    def wrap(self, original, entry, *extras):
        contents = (ROOT / "runtime" / entry).read_bytes()
        # Encode bytes as fixed-width decimal escapes for binary-safe literals.
        def literal(value):
            return b'"' + b"".join(b"\\%03d" % byte for byte in value) + b'"'

        arguments = []
        for extra in extras:
            if isinstance(extra, str):
                module = (ROOT / "runtime" / extra).read_bytes()
                arguments.append(b"assert(loadstring(" + literal(module) + b"))")
            else:
                arguments.append(literal(extra))
        append = b", " + b", ".join(arguments) if arguments else b""

        source = (b"return (function(...)\n" + contents + b"\nend)"
                  + b"(assert(loadstring(" + literal(original) + b"))" + append + b", ...)")
        return self.run(
            b"local source, name = ...; return string.dump(assert(loadstring(source, name)), true)",
            source, b"@slotbound-mod/" + entry.encode(),
        )

    def close(self):
        self.lua.lua_close(self.state)


def validate_entries(files):
    manifest = files[MANIFEST].decode("utf-8").splitlines()
    if manifest[0] != "SBIM001" or len(manifest) != int(manifest[1]) + 2:
        raise ValueError("Unexpected release manifest")
    for entry in manifest[2:]:
        checksum, length, name = entry.split("\t")
        data = files[name]
        if len(data) != int(length) or digest(data) != checksum:
            raise ValueError(f"Package verification failed for {name}")


def replace_checked(data, original, replacement):
    if data.count(original) != 1:
        raise ValueError(f"Expected exactly one package reference to {original!r}")
    return data.replace(original, replacement)


def update_manifest(files, replacements):
    updated = dict(files)
    manifest = files[MANIFEST]
    for name, data in replacements.items():
        if name != "main.lua":
            original = files[name]
            old_entry = f"{digest(original)}\t{len(original)}\t{name}\n".encode()
            new_entry = f"{digest(data)}\t{len(data)}\t{name}\n".encode()
            manifest = replace_checked(manifest, old_entry, new_entry)
        updated[name] = data

    updated[MANIFEST] = manifest
    # The manifest hash is pinned by the integrity module, whose hash is
    # referenced by the game's startup chunk. Keep all embedded pins in sync.
    pending = [MANIFEST]
    visited = set()
    while pending:
        name = pending.pop(0)
        if name in visited:
            raise ValueError("Unsupported cycle in the game's checksum references")
        visited.add(name)
        previous = hashlib.sha256(files[name]).digest()
        revised = hashlib.sha256(updated[name]).digest()
        old_hex, new_hex = previous.hex().encode(), revised.hex().encode()
        for other, data in updated.items():
            if other == name:
                continue
            result = data.replace(previous, revised).replace(old_hex, new_hex)
            result = result.replace(old_hex.upper(), new_hex.upper())
            if result != data:
                updated[other] = result
                if other not in pending:
                    pending.append(other)
    validate_entries(updated)
    return list(updated.items())


def modded_files(app, files):
    validate_entries(files)
    compiler = Compiler(app)
    try:
        changes = {
            "main.lua": compiler.wrap(files["main.lua"], "main.lua", "api.lua", "speed.lua", "panel.lua", "core.lua"),
            "conf.lua": compiler.wrap(files["conf.lua"], "conf.lua", b"slotbound_mods"),
        }
        for name in ["src/steam_client.lua", "src/stove_client.lua", "src/leaderboard.lua"]:
            changes[name] = compiler.wrap(files[name], "offline.lua", name.encode())
    finally:
        compiler.close()

    name = "src/save.lua"
    save = replace_checked(files[name], b"slotbound_full", b"slotbound_mods")
    changes[name] = replace_checked(save, b"SlotBound Full", b"SlotBound Mods")
    return update_manifest(files, changes)


def fingerprint():
    version = hashlib.sha256()
    for path in sorted([*ROOT.glob("*.py"), *ROOT.glob("runtime/*.lua")]):
        version.update(path.name.encode())
        version.update(path.read_bytes())
    return version.hexdigest()[:12]


def verify_signature(app):
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)


def build(source, parent):
    original_exe, original_pack = [(source / path).read_bytes() for path in EXPECTED]
    if digest(original_exe) != EXPECTED[EXE] or digest(original_pack) != EXPECTED[PACK]:
        raise ValueError(f"Requires an unmodified macOS Steam build {BUILD_ID} (Slotbound 1.0.4).")
    version = f"{BUILD_ID}-{fingerprint()}"
    app = parent / version / "Slotbound Mods.app"
    if app.exists():
        if not (app / MARKER).is_file() or (app / MARKER).read_text().strip() != version:
            raise ValueError(f"Another app exists at {app}. Choose a different build directory.")
        verify_signature(app)
        return app

    parent.mkdir(parents=True, exist_ok=True)
    print("Building a separate Slotbound Mods app...", flush=True)
    _, original_files = unpack(original_exe, original_pack)
    changed = modded_files(source, dict(original_files))
    patched_exe, patched_pack = bind_package(original_exe, original_pack, changed)
    with tempfile.TemporaryDirectory(prefix=".slotbound-", dir=parent) as temporary:
        staging = Path(temporary) / version
        staged_app = staging / app.name
        shutil.copytree(source, staged_app, symlinks=True)
        (staged_app / EXE).write_bytes(patched_exe)
        (staged_app / PACK).write_bytes(patched_pack)
        (staged_app / MARKER).write_text(version + "\n")
        info = staged_app / "Contents/Info.plist"
        entries = plistlib.loads(info.read_bytes())
        entries["CFBundleIdentifier"] = "local.slotbound.modapi"
        entries["CFBundleName"] = "Slotbound Mods"
        entries["CFBundleDisplayName"] = "Slotbound Mods"
        info.write_bytes(plistlib.dumps(entries))
        subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(staged_app)], check=True)
        verify_signature(staged_app)
        signed_exe = (staged_app / EXE).read_bytes()
        if image_digest(signed_exe) != image_digest(patched_exe):
            raise ValueError("Signing changed the game image used to bind the package")
        _, rebuilt = unpack(signed_exe, (staged_app / PACK).read_bytes())
        if rebuilt != changed:
            raise ValueError("Package contents changed during the build")
        try:
            staging.rename(app.parent)
        except OSError:
            if not (app / MARKER).is_file() or (app / MARKER).read_text().strip() != version:
                raise
            verify_signature(app)
    return app


def backup_profile(profile, destination):
    files = sorted(path for path in profile.glob("save*.dat") if path.is_file() and not path.is_symlink())
    if not files:
        return
    destination.mkdir(parents=True, exist_ok=True)
    snapshots = sorted(destination.glob("play-*.zip"))
    if snapshots:
        try:
            with zipfile.ZipFile(snapshots[-1]) as previous:
                if previous.namelist() == [path.name for path in files] and all(
                    previous.read(path.name) == path.read_bytes() for path in files
                ):
                    return
        except zipfile.BadZipFile:
            pass
    name = datetime.datetime.now().strftime("play-%Y%m%d-%H%M%S-%f.zip")
    with tempfile.TemporaryDirectory(dir=destination) as temp:
        archive = Path(temp) / name
        with zipfile.ZipFile(archive, "x", compression=zipfile.ZIP_DEFLATED) as backup:
            for path in files:
                backup.write(path, path.name)
        archive.rename(destination / name)
    for old in snapshots[:-9]:
        old.unlink()


def launch(app, build_directory, mute, game_args):
    # Start the original launcher binary with the same application ID Steam
    # supplies. It still performs its native Steam startup and license checks.
    environment = {**os.environ, "SteamAppId": "4459590", "SteamGameId": "4459590"}
    if mute:
        environment["ALSOFT_DRIVERS"] = "null"
    with (build_directory / "run.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError("Slotbound Mods is already running.") from None
        games = subprocess.run(["/usr/bin/pgrep", "-x", "Slotbound"], capture_output=True)
        if games.returncode == 0:
            raise RuntimeError("Close the running Slotbound game before starting Slotbound Mods.")
        if games.returncode != 1:
            raise RuntimeError("Could not check whether Slotbound is running.")
        backup_profile(SUPPORT / "slotbound_mods", build_directory / "save-backups/automatic")
        log = build_directory / "runtime.log"
        print(f"Starting Slotbound Mods. Runtime log at {log}", flush=True)
        with log.open("wb") as output:
            subprocess.run([str(app / EXE), *game_args], cwd=app / EXE.parent, env=environment,
                           stdout=output, stderr=subprocess.STDOUT, check=True)


def steam_launch_options(mute):
    if getattr(sys, "frozen", False):
        script = Path(sys.executable)
        command = f'"{script}"'
    else:
        command = f'/bin/zsh "{ROOT / "Launch.command"}"'
    silent = " --mute" if mute else ""
    return f'{command}{silent} --steam %command%'


def steam_source(arguments):
    if not arguments or arguments[0] == "%command%":
        raise ValueError("Steam must replace %command% with the original app path.")
    target = Path(arguments[0]).expanduser().resolve()
    if target.name == "Slotbound.app":
        source = target
    elif len(target.parents) > 2 and target.relative_to(target.parents[2]) == EXE:
        source = target.parents[2]
    else:
        raise ValueError("Steam did not pass a Slotbound app or executable.")
    if source.name != "Slotbound.app" or not (source / EXE).is_file():
        raise ValueError("Steam did not pass the supported Slotbound app path.")
    return source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--steam-app", type=Path)
    parser.add_argument("--build-dir", type=Path)
    parser.add_argument("--build-only", action="store_true")
    parser.add_argument("--mute", action="store_true", help="Use OpenAL Soft’s silent output driver")
    parser.add_argument("--steam-options", action="store_true", help="Print the Steam launch option")
    parser.add_argument("--steam", nargs=argparse.REMAINDER, metavar="COMMAND",
                        help="Launch using the original app path and arguments passed by Steam")
    args = parser.parse_args()
    if args.steam_options:
        print(steam_launch_options(args.mute))
        return
    try:
        if os.name == "nt":
            from windows import run
            return run(args, modded_files, fingerprint(), backup_profile)
        directory = (args.build_dir or SUPPORT / "Slotbound Mod API").expanduser().resolve()
        source = steam_source(args.steam) if args.steam is not None else (args.steam_app or STEAM_APP).expanduser().resolve()
        app = build(source, directory)
        print(app, flush=True)
        if not args.build_only:
            launch(app, directory, args.mute, args.steam[1:] if args.steam else [])
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Slotbound Mod API: {exc}")


if __name__ == "__main__":
    try:
        main()
    except (Exception, SystemExit) as error:
        if getattr(sys, "frozen", False) and str(error) != "0":
            print(error, file=sys.stderr)
            if sys.stdin and sys.stdin.isatty():
                input("Press Enter to close.")
        raise
