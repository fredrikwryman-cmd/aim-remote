#!/usr/bin/env python3
"""Las en Ad Hoc-IPA utan macOS-verktyg.

Skriver ut allt direktiv 03C vill se: SHA-256, bundle-id for app och
widget, provisioningprofilens namn, UUID, utgang och enheter, de
entitlements binaren faktiskt ar SIGNERAD med, om Google Cast finns med
och om Cast-testvyns markor ligger i binaren.

Profilen ar bara en ovre grans och bar ofta ett jokertecken for
nyckelringen. Det som galler vid korning ar de signerade entitlements,
som ligger som klartext-XML i kodsignaturen och lases har.

Signaturens GILTIGHET gar inte att avgora harifran; den maste lasas ur
codesign-utskriften i CI-loggen.
"""
import hashlib
import plistlib
import re
import sys
import zipfile
from pathlib import Path

MARKER = b"CAST-TESTVIEW-INBYGGD"
XML_BLOB = re.compile(b"<[?]xml[^\x00]{0,8000}?</plist>")


def profile_plist(blob: bytes) -> dict:
    # embedded.mobileprovision ar CMS-signerad; plisten ligger i klartext.
    start = blob.find(b"<?xml")
    end = blob.find(b"</plist>")
    if start < 0 or end < 0:
        return {}
    return plistlib.loads(blob[start:end + len(b"</plist>")])


def signed_entitlements(blob: bytes) -> dict:
    """De entitlements binaren faktiskt ar signerad med."""
    for match in XML_BLOB.finditer(blob):
        try:
            data = plistlib.loads(match.group(0))
        except Exception:
            continue
        if isinstance(data, dict) and "application-identifier" in data:
            return data
    return {}


def show_entitlements(ents: dict, indent: str) -> None:
    if not ents:
        return
    print(indent + "SIGNERADE entitlements (det som galler vid korning):")
    for key, value in sorted(ents.items()):
        print(indent + "  " + str(key) + ": " + str(value))


def main(path: str) -> int:
    p = Path(path)
    data = p.read_bytes()
    print("fil:      " + p.name)
    print("storlek:  " + str(len(data)) + " byte")
    print("sha256:   " + hashlib.sha256(data).hexdigest())

    z = zipfile.ZipFile(p)
    names = z.namelist()
    apps = sorted({n.split("/")[1] for n in names
                   if n.startswith("Payload/") and n.split("/")[1].endswith(".app")})
    for app in apps:
        base = "Payload/" + app
        info = plistlib.loads(z.read(base + "/Info.plist"))
        print("\n--- " + app)
        print("  bundle-id:      " + str(info.get("CFBundleIdentifier")))
        print("  visningsnamn:   " + str(info.get("CFBundleDisplayName")))
        print("  TR_VARIANT:     " + str(info.get("TR_VARIANT")))
        print("  version:        " + str(info.get("CFBundleShortVersionString"))
              + " (" + str(info.get("CFBundleVersion")) + ")")
        print("  Bonjour:        " + str(info.get("NSBonjourServices")))

        frameworks = sorted({n.split("/")[3] for n in names
                             if n.startswith(base + "/Frameworks/") and n.count("/") > 3})
        print("  Frameworks:     " + str(frameworks or "inga"))
        has_cast = any("GoogleCast" in f for f in frameworks)
        print("  GoogleCast:     " + ("JA" if has_cast else "NEJ"))

        exe = info.get("CFBundleExecutable")
        try:
            blob = z.read(base + "/" + str(exe))
        except KeyError:
            blob = b""
            print("  binaren hittades inte")
        if blob:
            print("  Cast-testvy:    " + ("JA" if MARKER in blob else "NEJ")
                  + "  (markor i binaren)")
            show_entitlements(signed_entitlements(blob), "  ")

        try:
            prof = profile_plist(z.read(base + "/embedded.mobileprovision"))
        except KeyError:
            prof = {}
        if prof:
            ents = prof.get("Entitlements", {})
            devices = prof.get("ProvisionedDevices") or []
            print("  profil:         " + str(prof.get("Name")))
            print("  profil-UUID:    " + str(prof.get("UUID")))
            print("  profil utgar:   " + str(prof.get("ExpirationDate")))
            print("  enheter:        " + str(len(devices)) + " st  " + str(devices))
            print("  profil app-id:  " + str(ents.get("application-identifier")))
            print("  profil grupper: "
                  + str(ents.get("com.apple.security.application-groups")))
            print("  profil nyckelr: " + str(ents.get("keychain-access-groups"))
                  + "  (ovre grans)")

        for ext in sorted(n for n in names
                          if n.startswith(base + "/PlugIns/")
                          and n.endswith(".appex/Info.plist")):
            einfo = plistlib.loads(z.read(ext))
            ebase = ext.rsplit("/Info.plist", 1)[0]
            print("\n  --- tillagg " + ebase.split("/")[-1])
            print("    bundle-id:    " + str(einfo.get("CFBundleIdentifier")))
            print("    visningsnamn: " + str(einfo.get("CFBundleDisplayName")))
            print("    TR_VARIANT:   " + str(einfo.get("TR_VARIANT")))
            try:
                eprof = profile_plist(z.read(ebase + "/embedded.mobileprovision"))
                print("    profil:       " + str(eprof.get("Name")))
                print("    enheter:      "
                      + str(len(eprof.get("ProvisionedDevices") or [])) + " st")
            except KeyError:
                print("    ingen inbaddad profil")
            eexe = einfo.get("CFBundleExecutable")
            try:
                show_entitlements(signed_entitlements(z.read(ebase + "/" + str(eexe))), "    ")
            except KeyError:
                pass
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
