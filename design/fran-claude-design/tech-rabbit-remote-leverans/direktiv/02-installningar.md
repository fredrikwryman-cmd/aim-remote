# Byggdirektiv 02 · Inställningar

Facit: `skarmar/installningar-ljus.png`, `skarmar/installningar-mork.png`. Mått i pt för 390 × 844.
Knapparna behåller sin stil (inte Touch-grönt). Bakgrunden är den nya, enligt `bakgrund/BAKGRUND.md`.

## Layout (uppifrån, horisontell marginal 15)
1. **Rubrik** "Inställningar": 56 hög, centrerad, 32 bold, `text_primar`.
2. **Appkort** 8 under: 360 × 100, radie 28, toning `kort`, kant 1 pt `kort_kant`, skugga `kort`, padding 18, gap 16.
   - App-tile 62 × 62, radie 18, toning `app_tile`, med Fredriks fjärrglyf (grön, `accent`). Glyfen är Fredriks egen tillgång och får inte tas bort.
   - "Tech Rabbit Remote" 24 bold `text_primar`, under "Din TV. Din kontroll." 16 regular `text_sekundar`.
3. **Grupp** 22 under: radie 26, samma yta, kant och skugga som kortet. Tre rader à 56, padding vänster 18, höger 16, ikonplats 32, ikon till text 14, avdelare 1 px `separator` med 14 inset:
   - `tv` 26 pt · "TV och anslutning" 17 · "Välj TV" 16 `text_sekundar` · `chevron.right` 14 semibold. Öppnar TV och anslutning.
   - `questionmark.circle` · "Hjälp" · `chevron.right`. Öppnar Hjälp som panel.
   - `iphone.radiowaves.left.and.right` · "Knappvibration" · systemets `Toggle`, tint `switch_pa`. Värdet är det sparade värdet.
4. **Version** 22 under: "v0.1.0 · Testversion", 14 regular, centrerad, `text_sekundar`.
5. **Flikfält**: som Fjärr (direktiv 01), med Inställningar aktiv.

## Rullning
`ScrollView`, rullar bara när Dynamic Type kräver det. Bakgrunden rullar inte.

## Andra skärmstorlekar
375 × 667: samma mått, innehållet ryms. 430 × 932: kort och grupp följer bredden (marginal 15).

## Ikoner
Bara SF Symbols. Inga egna ikoner utöver fjärrglyfen i app-tile, som är Fredriks tillgång.
