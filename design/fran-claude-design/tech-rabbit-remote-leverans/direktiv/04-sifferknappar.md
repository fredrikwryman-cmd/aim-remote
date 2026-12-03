# Byggdirektiv 04 · Sifferknappar

Facit: `skarmar/sifferknappar-halv-{ljus,mork}.png` (halv höjd, här utan TV-anslutning), `skarmar/sifferknappar-hel-{ljus,mork}.png` (hel höjd). Mått i pt för 390 × 844.
Knapparna behåller glasstilen (inte Touch-grönt). Bakom arket: Fjärr med den nya bakgrunden, dimmad.

Öppnas med "123" på fjärren.

## Ark
`.sheet`, `presentationDetents([.height(464), .large])`. Yta, kant, radie 38 och grabber som i direktiv 03. Arkhuvud 56: titel "Sifferknappar", "Klart" höger.

## Halv höjd (464)
Kolumn med 10 mellan, marginal 20:
1. **Varningsrad** (bara utan TV-anslutning): minst 48 hög, radie 16, yta `fara` 8 % (mörk 12 %), kant `fara` 18 % (mörk 28 %), `exclamationmark.triangle` 20 pt i `fara`, text "Inte ansluten. Siffran skickades inte." 15, knapp "Anslut" 32 hög, helt rundad, text 15 semibold `anslut_text`, yta #E3F5E8FF i ljust tema (ogenomskinlig för kontrastens skull), `anslut_yta` i mörkt. Ligger kvar tills anslutningen lyckas eller arket stängs.
2. **Sifferfält** 44 hög, radie 16, toning `kort`: inmatade siffror, annars "Skriv ett nummer" 17 `text_sekundar`.
3. **Tangenter** 3 × 4, varje 108 × 48, radie 18, glasknapp, gap 12 i sidled och 8 i höjdled: 1–9, sedan Radera (`delete.left` 26 pt), 0, OK (20 semibold). Siffror 26 regular.

## Hel höjd
Samma kontroller. Sifferfältet 108 hög med siffror 44 pt. Tangenter 108 × 72, gap 12. Tangenterna förankras mot nederkanten, 46 över arkets botten; sifferfältet ligger direkt under arkhuvudet.

## VoiceOver
"Siffra 0" till "Siffra 9", "Radera", "Bekräfta nummer", "Klart".

## Andra skärmstorlekar
375 × 667: halv höjd 464 gäller, tangenter 44 hög. 430 × 932: tangenterna följer bredden (marginal 20).

## Ikoner
Bara SF Symbols.
