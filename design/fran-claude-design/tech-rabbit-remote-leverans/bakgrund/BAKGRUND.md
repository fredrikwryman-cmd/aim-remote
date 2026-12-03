# Bakgrund, ljust och mörkt tema

Ligger under alla skärmar (Fjärr och Inställningar, och därmed bakom alla paneler). Följer telefonens ljusa och mörka läge.

**Facit:** `bakgrund-ljus.png` och `bakgrund-mork.png` (1170 × 2532 px, 3x av 390 × 844 pt), gjorda från Fredriks egna bakgrundsbilder.

**Bygga i kod:** beskrivningen nedan (samma värden i `bakgrund.json`, och som färdig vektor i `bakgrund-ljus.svg` / `bakgrund-mork.svg`) återger bilderna nära men inte pixelexakt. Färger är hex med opacitet (#RRGGBBAA). Stopp anges 0–1.

Skalning på andra skärmstorlekar: lagren ritas i 390 × 844-systemet och skalas proportionellt så att ytan fylls (motsvarar aspect fill), centrerat. Bakgrunden går under statusfältet och hemindikatorn (`ignoresSafeArea()`) och rullar inte med innehållet.

I SwiftUI: bas och panel med `LinearGradient` (panel klippt med en triangel-`Path`), glöden med `RadialGradient` skalad i höjdled med `scaleEffect(x: 1, y: radieY/radieX, anchor: centrum)`, bågen som `Path` med `addCurve` och `.stroke(LinearGradient)`, glödlinjen med `.blur(radius:)`.

### Ljust tema
Fyra lager i ordning, i ett koordinatsystem på 390 × 844 pt (0,0 uppe till vänster):
1. **Bas** (hela ytan): linjär från (390, 0) till (0, 844). Stopp: #E0E5EEFF vid 0.0, #EBEEF5FF vid 0.45, #EEF1F6FF vid 1.0.
2. **Diagonal glanspanel** (triangel med hörnen (0, 0), (291, 0), (0, 430)): linjär toning från (0, 0) till (200, 200). Stopp: #EFF1F6FF vid 0.0, #F2F3F8FF vid 1.0.
3. **Grön glöd** (hela ytan): radiell, centrum (405, 805), radie 330 pt i sidled och 470 pt i höjdled (elliptisk). Stopp: #7EFCB2FF vid 0.0, #A2FAC6F2 vid 0.3, #D2F8E0B3 vid 0.6, #E6F6EF00 vid 1.0.
4. **Båge**: kubisk kurva `M0 537 C 130 548, 300 622, 390 795`, linjebredd 1.2 pt, linjär färgtoning längs kurvan från (0, 537) till (390, 795). Stopp: #FFFFFFCC vid 0.0, #FFFFFFF2 vid 0.6, #FFFFFFB3 vid 1.0. Under linjen samma kurva som glöd: linjebredd 5 pt, oskärpa 3 pt, opacitet 0.6.

### Mörkt tema
Fyra lager i ordning, i ett koordinatsystem på 390 × 844 pt (0,0 uppe till vänster):
1. **Bas** (hela ytan): linjär, uppifrån och ned (vinkel 180°). Stopp: #0E161AFF vid 0.0, #0B1319FF vid 0.5, #090F14FF vid 1.0.
2. **Diagonal glanspanel** (triangel med hörnen (0, 0), (263, 0), (0, 411)): linjär toning från (0, 300) till (230, 40). Stopp: #181D21FF vid 0.0, #2E3337FF vid 0.55, #404446FF vid 1.0.
3. **Grön glöd** (hela ytan): radiell, centrum (410, 770), radie 380 pt i sidled och 430 pt i höjdled (elliptisk). Stopp: #06A63AFF vid 0.0, #047A2DD9 vid 0.3, #04401F80 vid 0.65, #04401F00 vid 1.0.
4. **Båge**: kubisk kurva `M0 529 C 130 540, 300 612, 390 770`, linjebredd 1.0 pt, linjär färgtoning längs kurvan från (0, 529) till (390, 770). Stopp: #FFFFFF59 vid 0.0, #E6F2EEB3 vid 0.5, #46FF7AE6 vid 1.0. Under linjen samma kurva som glöd: linjebredd 6 pt, oskärpa 4 pt, opacitet 0.45.
