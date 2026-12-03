# Byggdirektiv 03 · TV och anslutning

Facit: `skarmar/tv-och-anslutning-{ljus,mork}.png`, `tv-och-anslutning-kod-{ljus,mork}.png`, `tv-och-anslutning-glom-{ljus,mork}.png`. Mått i pt för 390 × 844.
Knapparna behåller sin stil (inte Touch-grönt). Bakom arket syns Fjärr med den nya bakgrunden, dimmad med `ark_dimning`.

Öppnas från TV-symbolen, "Anslut" eller Inställningar → TV och anslutning.

## Ark
`.sheet`, `presentationDetents([.large])`. Arkets yta `ark_yta`, övre kant 1 pt `ark_kant`, hörnradie 38, grabber 36 × 5 (`ark_greppbar`), skugga `ark`.
Arkhuvud 56 hög: titel "TV och anslutning" 17 semibold centrerad, "Klart" höger 17 semibold `accent_text`.

## Huvudvy (horisontell marginal 15)
1. **TV-kort** (4 under huvudet): radie 26, toning `kort`, padding 18.
   - Tile 52 × 52, radie 15, `app_tile`, med SF Symbol `tv` 28 pt i `accent`. Gap 14.
   - TV-namn 20 semibold (den sparade/anslutna TV:ns namn). Under: prick 8 + status 15 `text_sekundar` (texten följer anslutningsläget).
   - IP-adress eller värdnamn 12 under: 14, monospace, `text_sekundar`.
   - Knapp "Anslut" 14 under: full bredd, 50 hög, helt rundad, yta `anslut_yta`, text 17 semibold `anslut_text`.
2. **Grupp** 14 under, radie 26: rad "Parkoppla" (`link` 26 pt, chevron) · avdelare · rad "Glöm parkoppling" (`tv` 26 pt, text i `fara`, ingen chevron). Rader minst 56 hög.
3. **Sektionsrubrik** "TV-APPARATER I NÄRHETEN" (13 semibold, versaler, +0,3), marginal 31, 22 över, 8 under. Höger: "Sök igen" 15 semibold `accent_text` med `arrow.clockwise` 16 pt.
4. **Lista**, radie 26: rader med `tv` 26 pt, namn 17, adress 14 `text_sekundar`. Sparad/vald TV har `checkmark` 20 pt semibold i `accent`. Sista raden under sökning: `ProgressView` + "Söker i nätverket…" 15 `text_sekundar`, 52 hög.
`ScrollView` i arket.

## Kodvy (tv-och-anslutning-kod)
Push inuti arket. Huvud: "Tillbaka" (`chevron.left` 22 pt + text 17, `accent_text`) vänster, titel "Parkoppla".
- "Ange koden på TV:n" 22 bold centrerad, 18 under huvudet. Under: "Sex tecken, bokstäver och siffror, visas på <TV-namn>" 15 `text_sekundar`.
- Sex kodrutor 44 × 56, radie 13, gap 8, centrerade, 24 under. Ruta i fokus: kant 2 pt `accent` med markör. Övriga: kant 1 pt `kort_kant`.
- "Bekräfta kod" 24 under: full bredd (marginal 20), 50 hög. Aktiv exakt när sex tecken är ifyllda, annars opacitet 0,38.
- Tangentbord: systemets, `.asciiCapable`, versaler, ingen autokorrigering, `.oneTimeCode`, returtangent "klar". Endast A–Z och 0–9, max sex tecken.

## Glöm parkoppling (tv-och-anslutning-glom)
Systemets `.confirmationDialog`. Titel "Glöm parkoppling med <namn>?", meddelande "<adress>. Tech Rabbit Remote kan inte styra den här TV:n förrän du parkopplar igen.", knappar "Glöm <namn>" (destructive) och "Avbryt".
Namn, adress och åtgärden hämtas från ett och samma objekt: den sparade TV som raden gäller (`confirmationDialog(presenting:)`). Ingen ny uppslagning när knappen trycks. Finns ingen sparad TV visas inte raden.

## Andra skärmstorlekar
375 × 667: listan rullar; kodvyn ryms ovanför tangentbordet. 430 × 932: följer bredden.

## Ikoner
Bara SF Symbols.
