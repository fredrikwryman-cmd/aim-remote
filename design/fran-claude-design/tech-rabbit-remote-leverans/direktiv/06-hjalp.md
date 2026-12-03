# Byggdirektiv 06 · Hjälp

Facit: `skarmar/hjalp-topp-{ljus,mork}.png` (överst) och `skarmar/hjalp-slut-{ljus,mork}.png` (rullad till slutet). Mått i pt för 390 × 844.
Bakom arket: Inställningar med den nya bakgrunden, dimmad.

Öppnas från Inställningar → Hjälp, som panel. Stängs med "Klart" eller genom att dra ned arket.

## Ark
`.sheet`, `presentationDetents([.large])`. Arkhuvud 56: titel "Hjälp", "Klart" höger.

## Innehåll (`ScrollView`, marginal 15)
Tre kort i ordning, radie 26, toning `kort`, padding 18, 16 mellan:
1. **Kom igång**: rubrik 22 bold, sedan appens befintliga text (16, radhöjd 23, `text_sekundar`).
2. **Knappar**: rubrik, sedan en rad per knapp: ikon 22 pt i 28 bred kolumn, namn 16 semibold, förklaring 15 `text_sekundar`. Raderna 9 i vertikal padding. Ikoner: `power` (röd), `chevron.up` (Kanal och Volym), `list.bullet.rectangle`, `speaker.slash`, `gearshape`, `keyboard`, "123" (text 15 semibold), `mic`, `arrow.left`, `house`. Texterna är appens befintliga.
3. **Om Tech Rabbit Remote**: rubrik, tile 48 × 48 (radie 14, `app_tile`, Fredriks fjärrglyf), "Tech Rabbit Remote" 17 semibold, "v0.1.0 · Testversion" 14, sedan appens befintliga text.
Efter sista kortet: 34 i bottenmarginal. Ingen avslutande text eller knapp.

## Andra skärmstorlekar
Rullar på alla storlekar.

## Ikoner
Bara SF Symbols, plus Fredriks fjärrglyf i tile (hans tillgång, får inte tas bort).
