# Byggdirektiv 05 · Tangentbord

Facit: `skarmar/tangentbord-tomt-{ljus,mork}.png`, `skarmar/tangentbord-ifyllt-{ljus,mork}.png`. Mått i pt för 390 × 844.
Knapparna behåller glasstilen (inte Touch-grönt). Bakom arket: Fjärr med den nya bakgrunden, dimmad.

Öppnas med tangentbordssymbolen på fjärren.

## Ark
`.sheet`, `presentationDetents([.large])`. Arkhuvud 56: titel "Tangentbord", "Klart" höger.

## Layout (marginal 20)
1. **Etikett** "TEXT TILL TV:N" (13 semibold, versaler), 8 under huvudet, indrag 12.
2. **Textfält** 8 under: 52 hög, radie 16, toning `kort`, kant 2 pt `accent` i fokus, text 17. Platshållare "Skriv här".
3. **Knapprad** 14 under, gap 10:
   - Radera ett tecken: 56 × 50, glasknapp, `delete.left` 24 pt. Skickar TV:ns raderingskommando. Aktiv när TV:n är ansluten, oavsett textfältet.
   - Enter/sök: 56 × 50, glasknapp, `return` 24 pt. Skickar TV:ns Enter-kommando. Aktiv när TV:n är ansluten.
   - Skicka text: resten av bredden, 50 hög, helt rundad, yta `anslut_yta`, text 17 semibold `accent_text` med `paperplane` 18 pt. Inaktiv (opacitet 0,38) när fältet är tomt, aktiv med minst ett tecken.
4. **Hjälptext** 12 under: "Texten skickas till fältet som är markerat på TV:n." 13 `text_sekundar`, indrag 32.
5. iOS-tangentbordet (systemets) är framme; returtangent "sök".

## Andra skärmstorlekar
Allt ligger ovanför tangentbordet på alla storlekar.

## Ikoner
Bara SF Symbols.
