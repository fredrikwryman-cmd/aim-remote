#!/usr/bin/env python3
"""Listar kontots App ID:n via App Store Connect-API:t.

Bara lasning. Ingenting skapas, andras eller tas bort: App ID:n och
provisioningprofiler for V2 skapas av xcodebuild med
-allowProvisioningUpdates, inte harifran.

Steget finns for att loggen ska visa exakt vilka identifierare som fanns
fore arkiveringen och vilka som tillkom efter. Sa gar det att se om
API-nyckeln raknade med att skapa dem eller om de redan fanns.

Svarar API:t 401 eller 403 skrivs det ut i klartext: da racker inte
nyckelns behorighet, och resurserna maste skapas for hand i
Developer-portalen.

Kraver pyjwt och cryptography samt ASC_KEY_PATH, ASC_KEY_ID och
ASC_ISSUER_ID i miljon.

Avslutar alltid med 0: listningen ar en hjalp, inte ett krav.

Anvandning: asc_list_identifiers.py [etikett]
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

API = "https://api.appstoreconnect.apple.com"

# De identifierare direktiv 03C handlar om. Ovriga listas ocksa, men de
# har far en egen rad sa att de gar att se direkt.
INTRESSANTA = ["se.aim.remote", "se.aim.remote.widget",
               "se.aim.remote.v2", "se.aim.remote.v2.widget"]


def token() -> str:
    import jwt

    with open(os.environ["ASC_KEY_PATH"]) as handle:
        key = handle.read()
    now = int(time.time())
    return jwt.encode(
        {
            "iss": os.environ["ASC_ISSUER_ID"],
            "iat": now,
            "exp": now + 600,
            "aud": "appstoreconnect-v1",
        },
        key,
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(path: str, bearer: str):
    request = urllib.request.Request(
        API + path, headers={"Authorization": "Bearer " + bearer}, method="GET"
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def main() -> int:
    label = sys.argv[1] if len(sys.argv) > 1 else "App ID:n"
    print(f"== {label} ==")
    try:
        bearer = token()
    except Exception as error:  # noqa: BLE001 - listningen far aldrig falla korningen
        print(f"Kunde inte signera API-anropet: {error}")
        return 0

    try:
        payload = call("/v1/bundleIds?limit=200", bearer)
    except urllib.error.HTTPError as error:
        body = error.read().decode("utf-8", "replace")[:400]
        print(f"HTTP {error.code} fran /v1/bundleIds")
        if error.code in (401, 403):
            print("Nyckelns behorighet racker inte for att lasa App ID:n.")
            print("Da racker den inte heller for att skapa dem: V2:s App ID:n")
            print("och App Group maste skapas for hand i Developer-portalen.")
        print(body)
        return 0
    except Exception as error:  # noqa: BLE001
        print(f"Anropet gick inte att genomfora: {error}")
        return 0

    found = {}
    for item in payload.get("data", []):
        attributes = item.get("attributes", {})
        identifier = attributes.get("identifier")
        if identifier:
            found[identifier] = attributes.get("name") or ""

    print(f"Kontot har {len(found)} App ID:n.")
    for wanted in INTRESSANTA:
        if wanted in found:
            print(f"  FINNS   {wanted}  ({found[wanted]})")
        else:
            print(f"  SAKNAS  {wanted}")

    other = sorted(k for k in found if k not in INTRESSANTA)
    if other:
        print("Ovriga: " + ", ".join(other))

    # App Groups har ingen publik endpoint i App Store Connect-API:t, sa de
    # gar inte att lista harifran. Att en app med app-groups-rattighet
    # signeras utan fel ar det bevis vi kan fa.
    print("App Groups gar inte att lasa via API:t och listas darfor inte.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
