#!/usr/bin/env python3
"""Kontrollerar att en byggd .app tillhor ratt variant och att Google Cast
ligger dar det ska.

    python3 scripts/check_variant.py <sokvag till .app> stabil|v2

Allt som kontrolleras lases ur den byggda produkten, inte ur kallkoden:
Info.plist i appen och i widgeten, mappen Frameworks, de lankade biblioteken
enligt otool och strangarna i binaren. Entitlements-filerna kontrolleras
separat med --entitlements, eftersom ett osignerat bygge inte bar med sig
nagra.

Skriptet skriver ut varje kontroll och avslutar med 1 vid forsta fel.
"""

from __future__ import annotations

import plistlib
import subprocess
import sys
from pathlib import Path

# Markoren finns bara i App/Cast/CastTestView.swift, som bara kompileras nar
# CAST_TESTVIEW ar satt.
MARKER = b"CAST-TESTVIEW-INBYGGD"

VARIANTS = {
    "stabil": {
        "app_id": "se.aim.remote",
        "widget_id": "se.aim.remote.widget",
        "widget_dir": "TechRabbitWidget.appex",
        "display_name": "Tech Rabbit Remote",
        "widget_display_name": "Tv-kontroll",
        "bonjour": ["_androidtvremote2._tcp"],
        "app_group": "group.se.aim.remote",
        "keychain_suffix": "se.aim.remote.shared",
        "cast": False,
    },
    "v2": {
        "app_id": "se.aim.remote.v2",
        "widget_id": "se.aim.remote.v2.widget",
        "widget_dir": "TechRabbitWidgetV2.appex",
        "display_name": "TechRabbit Remote V2",
        "widget_display_name": "Tv-kontroll V2",
        "bonjour": [
            "_androidtvremote2._tcp",
            "_googlecast._tcp",
            "_CC1AD845._googlecast._tcp",
        ],
        "app_group": "group.se.aim.remote.v2",
        "keychain_suffix": "se.aim.remote.v2.shared",
        "cast": True,
    },
}

failures: list[str] = []


def check(ok: bool, text: str) -> None:
    print(("  OK   " if ok else "  FEL  ") + text)
    if not ok:
        failures.append(text)


def read_plist(path: Path) -> dict:
    with path.open("rb") as handle:
        return plistlib.load(handle)


def binary_path(bundle: Path) -> Path:
    info = read_plist(bundle / "Info.plist")
    name = info.get("CFBundleExecutable") or bundle.stem
    return bundle / name


def linked_libraries(binary: Path) -> str:
    try:
        return subprocess.run(
            ["otool", "-L", str(binary)],
            check=True, capture_output=True, text=True,
        ).stdout
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"  (otool gick inte att kora: {error})")
        return ""


def check_app(app: Path, variant: str) -> None:
    want = VARIANTS[variant]
    print(f"\n== {app} som variant {variant} ==")

    info = read_plist(app / "Info.plist")
    check(info.get("CFBundleIdentifier") == want["app_id"],
          f"bundle-id {info.get('CFBundleIdentifier')!r} ska vara {want['app_id']!r}")
    check(info.get("TR_VARIANT") == variant,
          f"TR_VARIANT {info.get('TR_VARIANT')!r} ska vara {variant!r}")
    check(info.get("CFBundleDisplayName") == want["display_name"],
          f"visningsnamn {info.get('CFBundleDisplayName')!r} ska vara {want['display_name']!r}")
    check(info.get("NSBonjourServices") == want["bonjour"],
          f"NSBonjourServices {info.get('NSBonjourServices')!r} ska vara {want['bonjour']!r}")

    # Inbaddade ramverk.
    frameworks = app / "Frameworks"
    names = sorted(p.name for p in frameworks.iterdir()) if frameworks.is_dir() else []
    has_cast_framework = any(n.startswith("GoogleCast") for n in names)
    print(f"  Frameworks: {names or 'inga'}")
    check(has_cast_framework == want["cast"],
          f"GoogleCast.framework inbaddat={has_cast_framework}, ska vara {want['cast']}")

    # Lankade bibliotek enligt binaren sjalv.
    binary = binary_path(app)
    check(binary.is_file(), f"binaren finns: {binary}")
    if binary.is_file():
        libs = linked_libraries(binary)
        if libs:
            linked_cast = "GoogleCast" in libs
            check(linked_cast == want["cast"],
                  f"binaren lankar GoogleCast={linked_cast}, ska vara {want['cast']}")

        blob = binary.read_bytes()
        has_marker = MARKER in blob
        check(has_marker == want["cast"],
              f"testvyns markor i binaren={has_marker}, ska vara {want['cast']}")

    # Widgeten.
    widget = app / "PlugIns" / want["widget_dir"]
    check(widget.is_dir(), f"widgeten finns: {widget.name}")
    if widget.is_dir():
        winfo = read_plist(widget / "Info.plist")
        check(winfo.get("CFBundleIdentifier") == want["widget_id"],
              f"widgetens bundle-id {winfo.get('CFBundleIdentifier')!r}"
              f" ska vara {want['widget_id']!r}")
        check(winfo.get("TR_VARIANT") == variant,
              f"widgetens TR_VARIANT {winfo.get('TR_VARIANT')!r} ska vara {variant!r}")
        check(winfo.get("CFBundleDisplayName") == want["widget_display_name"],
              f"widgetens visningsnamn {winfo.get('CFBundleDisplayName')!r}"
              f" ska vara {want['widget_display_name']!r}")
        # Widgeten ska aldrig ha Cast, inte ens i V2.
        wbin = binary_path(widget)
        if wbin.is_file():
            wlibs = linked_libraries(wbin)
            if wlibs:
                check("GoogleCast" not in wlibs,
                      "widgeten lankar inte GoogleCast")

    # Ingen av varianterna far se den andras grupper i sin Info.plist.
    other = VARIANTS["v2" if variant == "stabil" else "stabil"]
    check(info.get("CFBundleIdentifier") != other["app_id"],
          f"bundle-id ar inte den andra variantens ({other['app_id']})")


def check_entitlements(variant: str, device: Path, simulator: Path) -> None:
    want = VARIANTS[variant]
    other = VARIANTS["v2" if variant == "stabil" else "stabil"]
    print(f"\n== entitlements for {variant} ==")
    for path in (device, simulator):
        plist = read_plist(path)
        groups = plist.get("com.apple.security.application-groups", [])
        keychain = plist.get("keychain-access-groups", [])
        check(groups == [want["app_group"]],
              f"{path.name}: app-grupper {groups} ska vara [{want['app_group']!r}]")
        check(any(g.endswith(want["keychain_suffix"]) for g in keychain),
              f"{path.name}: nyckelringsgrupp med {want['keychain_suffix']} finns")
        # Exakt jamforelse, aldrig delstrang: "group.se.aim.remote" ar en
        # delstrang av "group.se.aim.remote.v2".
        check(not any(g == other["app_group"] for g in groups),
              f"{path.name}: ingen grupp fran {other['app_group']}")
        check(not any(g.endswith(other["keychain_suffix"]) for g in keychain),
              f"{path.name}: ingen nyckelringsgrupp fran den andra varianten")


def main(argv: list[str]) -> int:
    if len(argv) >= 2 and argv[0] == "--entitlements":
        variant = argv[1]
        if variant not in VARIANTS:
            print(f"Okand variant: {variant}", file=sys.stderr)
            return 2
        if variant == "stabil":
            check_entitlements(variant,
                               Path("App/AiMRemote.entitlements"),
                               Path("App/Simulator.entitlements"))
            check_entitlements(variant,
                               Path("Widget/Widget.entitlements"),
                               Path("Widget/Simulator.entitlements"))
        else:
            check_entitlements(variant,
                               Path("V2/AiMRemoteV2.entitlements"),
                               Path("V2/SimulatorV2.entitlements"))
            check_entitlements(variant,
                               Path("V2/WidgetV2.entitlements"),
                               Path("V2/WidgetSimulatorV2.entitlements"))
    elif len(argv) == 2:
        app, variant = Path(argv[0]), argv[1]
        if variant not in VARIANTS:
            print(f"Okand variant: {variant}", file=sys.stderr)
            return 2
        if not app.is_dir():
            print(f"Hittar ingen app: {app}", file=sys.stderr)
            return 2
        check_app(app, variant)
    else:
        print(__doc__, file=sys.stderr)
        return 2

    print()
    if failures:
        print(f"{len(failures)} kontroll(er) foll:", file=sys.stderr)
        for text in failures:
            print(f"  - {text}", file=sys.stderr)
        return 1
    print("Alla kontroller gick igenom.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
