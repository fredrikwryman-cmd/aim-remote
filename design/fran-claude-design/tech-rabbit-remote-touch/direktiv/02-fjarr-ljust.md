# Byggdirektiv: Fjärr, ljust tema

Bild: `skarmar/fjarr-ljust.png` (1170 × 2532 px = 390 × 844 pt @3x). Bilden gäller. Alla mått nedan är uppmätta i bilden och anges i punkter (pt) för iPhone 390 × 844, med x och y räknade från skärmens övre vänstra hörn (inte från säker yta). Värden för båda temana finns i `tokens.json`.

## Vad som ändras jämfört med dagens app

1. Bakgrunden byggs i kod: linjär basgradient, grön elliptisk glöd nere till höger och ett diagonalt glansband som följer telefonens lutning (CoreMotion). Ingen bild, ingen automatisk gungning.
2. Styrkorsets kolumnavstånd blir 12 pt (tidigare 30,5). Radavståndet är oförändrat 12 pt, så korset blir lika tätt åt båda håll.
3. Flikraden (Fjärr, Inställningar) är 25 % större: ikon 35 pt, etikett 16 pt, understrykning 50 × 4 pt.

## Oförändrat (byggs inte om)

Knappuppsättning, ordning och funktioner, rubrikraden med strömknapp, TV-namn och TV-knapp, statusraden, alla gröna Touch-knappars gradient, kant, skuggor, hörnradier och storlekar, ikonernas storlek, typsnitt och färger utöver det som står under ändringar. Inställningar-skärmen rörs inte.

## Vertikal förankring

Allt innehåll förankras uppifrån. Första elementet (rubrikraden) börjar 59 pt från skärmens överkant. Elementen staplas med de avstånd som anges nedan. All överbliven höjd hamnar under sista elementet (mediaraden), mellan dess underkant och flikradens överkant. På 390 × 844 är det 44 pt (684 till 728). Flikraden ligger fast mot nederkanten: dess underkant ligger direkt på den nedre säkra ytan (34 pt från skärmens underkant på 844 pt).

## Bakgrund

Täcker hela skärmen inklusive säkra ytor, under allt innehåll.

- Basgradient, glöd och glansband: exakta stopp, färger och opaciteter under `bakgrund.ljust` och `glans` i `tokens.json`.
- Glansbandet: vinkel 32,6°, 520 × 3200 pt, centrum (195, 422) i vila, oskärpa 9 pt, toppopacitet .85.
- Rörelse: x = 195 − lutningX × 300, y = 422 − lutningY × 460 (båda axlarna inverterade). Lutningen mäts relativt en baslinje som glider med faktor 0,004 per bildruta mot nuvarande läge, fullt utslag vid 25°, utjämning 0,12 per bildruta.
- Opaciteten faller med avståndet från centrum enligt formeln i `tokens.json`.
- Reducera rörelse på: bandet står stilla i centrum med toppopacitet.

## Rubrikrad (y 59, höjd 52)

| Element | x | y | b × h | Detaljer |
|---|---|---|---|---|
| Strömknapp | 22 | 57,5 | 55 × 55 | Cirkel. radiell gradient, centrum 40 % / 35 %: #FFFFFF vid 0 %, #FBE9EA vid 55 %, #F4D6D8 vid 100 %; kant 1 pt #FFFFFF 90 %; skuggor: inre 0/1 pt #FFFFFF, yttre y 8 pt oskärpa 18 pt #E8323A 16 %. Ikon SF Symbol `power`, 24 pt, semibold, #E8323A. Tillgänglighetsetikett "Slå på eller av TV:n". |
| TV-namn | 92 | 63,5 | max 210 × 25 | Dynamisk: namnet på den anslutna TV:n. SF Pro 21 pt semibold, radhöjd 25, spärrning −0,3, #111417, en rad, trunkeras med "…". |
| Undertitel | 92 | 89,5 | max 210 × 17 | Fast text "Tech Rabbit Remote". SF Pro 13 pt regular, radhöjd 17, #646C75. |
| TV-knapp | 317 | 63 | 48 × 44 | Ingen bakgrund. Ikon SF Symbol `tv`, 28 pt, light, #16191C, högerjusterad i knappen (högerkant x 365). Öppnar TV och anslutning. |

## Statusrad (y 119, höjd 34, 8 pt under rubrikraden)

| Element | x | y | b × h | Detaljer |
|---|---|---|---|---|
| Statusprick | 26 | 132,5 | 7 × 7 | Cirkel #1FB24E. |
| Statustext | 43 | 126 | auto × 20 | Dynamisk: anslutningsstatus (t.ex. "Ansluten" när appen är ansluten). SF Pro 16 pt regular, spärrning −0,1, #157535. |

Statusraden visar bara status. Anslut-knappen finns inte på denna skärm.

## Kontrollyta (x 11, y 164, b 369, 11 pt under statusraden)

Inre utfyllnad 16,5 pt vänster och höger, 20 pt upptill. Tre sektioner med 18 pt mellan. Alla gröna knappar: gradient, kant och skugga enligt dagens app (skugga inre topp 0/1,5 pt #FFFFFF 60 %, inre botten 0/−2 pt #0A5A14 22 %, yttre y 6 pt oskärpa 14 pt #146E28 22 %), ikonfärg #0A1A0D.

### Översta sektionen (y 184, höjd 133)

Fyra kolumner à 75 pt med 12 pt mellanrum.

| Element | x | y | b × h | Hörn | Ikon |
|---|---|---|---|---|---|
| Kanal (vippa) | 27,5 | 184 | 75 × 133 | 38 | Övre halva 75 × 52 vid y 185 `chevron.up`, etikett "Kanal" 14 pt bold i mitten (höjd 27), nedre halva 75 × 52 vid y 264 `chevron.down`. Chevroner 24 pt bold. |
| Meny | 114,5 | 189 | 75 × 47 | 24 | `list.bullet.rectangle`, 24 pt, semibold |
| TV:ns inställningar | 114,5 | 265 | 75 × 47 | 24 | `gearshape`, 24 pt, semibold |
| Ljud av | 201,5 | 189 | 75 × 47 | 24 | `speaker.slash`, 22 pt, semibold |
| Tangentbord | 201,5 | 265 | 75 × 47 | 24 | `keyboard`, 24 pt, medium |
| Volym (vippa) | 288,5 | 184 | 75 × 133 | 38 | Som Kanal, etikett "Volym". |

Lodrätt avstånd mellan de små knapparna: 29 pt.

### Styrkors (y 335, höjd 282)

Tre kolumner à 89 pt med 12 pt mellanrum (x 50, 151, 252), tre rader à 86 pt med 12 pt mellanrum (y 335, 433, 531). Gröna knappar 89 × 86, hörn 26, chevroner 26 pt bold.

| Element | x | y | b × h | Detaljer |
|---|---|---|---|---|
| 123 | 58,5 | 348 | 72 × 60 | Ingen bakgrund. Text "123" SF Pro 30 pt regular, #16191C. |
| Upp | 151 | 335 | 89 × 86 | `chevron.up` |
| Röst | 266,5 | 348 | 60 × 60 | Ingen bakgrund. `mic`, 26 pt, regular, #16191C. |
| Vänster | 50 | 433 | 89 × 86 | `chevron.left` |
| OK | 151 | 433 | 89 × 86 | Text "OK" SF Pro 22 pt bold, spärrning −0,3, #0A1A0D. |
| Höger | 252 | 433 | 89 × 86 | `chevron.right` |
| Tillbaka | 64,5 | 544 | 60 × 60 | Ingen bakgrund. `arrow.left`, 26 pt, regular, #16191C. |
| Ned | 151 | 531 | 89 × 86 | `chevron.down` |
| Hem | 266,5 | 544 | 60 × 60 | Ingen bakgrund. `house`, 26 pt, regular, #16191C. |

### Mediarad (y 635, höjd 49)

Fyra gröna knappar 75 × 49, hörn 25, 11 pt mellanrum, x 29, 115, 201, 287.

| Element | Ikon |
|---|---|
| Föregående | `backward`, 22 pt, semibold |
| Spela | `play`, 22 pt, semibold |
| Pausa | `pause`, 22 pt, semibold |
| Nästa | `forward`, 22 pt, semibold |

Mediaradens underkant: y 684. Det är sista elementet.

## Flikrad (y 728, höjd 82, b 390)

Ingen bakgrund eller ram. Utfyllnad 12 pt vänster, 10 pt höger. Två lika breda flikar: Fjärr x 12–196, Inställningar x 196–380.

| Element | Mått | Detaljer |
|---|---|---|
| Ikon | 35 × 35, överkant y 733 | Fjärr aktiv: egen ikon `ikoner/flik-fjarr-aktiv.svg` fylld #1FB24E. Inaktiv: `ikoner/flik-fjarr-inaktiv.svg` i #646C75. Inställningar: `ikoner/flik-installningar.svg` (alternativ SF Symbol `slider.horizontal.3`, 30 pt, regular). |
| Etikett | höjd 20, överkant y 772, 4 pt under ikonen | SF Pro 16 pt, semibold när aktiv, medium när inaktiv, spärrning −0,1. Aktiv #157535, inaktiv #646C75. |
| Understrykning | 50 × 4, hörn 2, y 801, 5 pt under etiketten | Bara på aktiv flik, #157535, centrerad under etiketten (x 79 för Fjärr). Inaktiv flik reserverar samma höjd utan streck. |

## Ikoner

Ikonerna i bilden är ritade och finns som SVG i mappen `ikoner/` (24 × 24 viewBox, linjebredd enligt filen). Bygg med dem så blir det exakt som bilden. SF Symbol-namnen i tabellerna är närmaste systemmotsvarighet om ni hellre använder SF Symbols, med punktstorlek och vikt angivna.

| Knapp | SVG | Närmaste SF Symbol |
|---|---|---|
| Ström | strom.svg | power, 24 pt, semibold |
| TV | tv.svg | tv, 28 pt, light |
| Kanal/Volym upp, ned | chevron-upp-vippa.svg, chevron-ned-vippa.svg | chevron.up / chevron.down, 24 pt, bold |
| Meny | lista.svg | list.bullet.rectangle, 24 pt, semibold |
| TV:ns inställningar | kugghjul.svg | gearshape, 24 pt, semibold |
| Ljud av | ljud-av.svg | speaker.slash, 22 pt, semibold |
| Tangentbord | tangentbord.svg | keyboard, 24 pt, medium |
| Styrkors | chevron-*-styrkors.svg | chevron.up/down/left/right, 26 pt, bold |
| Röst | mikrofon.svg | mic, 26 pt, regular |
| Tillbaka | tillbaka.svg | arrow.left, 26 pt, regular |
| Hem | hem.svg | house, 26 pt, regular |
| Föregående, Spela, Pausa, Nästa | foregaende.svg, spela.svg, pausa.svg, nasta.svg | backward / play / pause / forward, 22 pt, semibold |
| Flik Fjärr | flik-fjarr-aktiv.svg, flik-fjarr-inaktiv.svg | ingen motsvarighet, använd SVG |
| Flik Inställningar | flik-installningar.svg | slider.horizontal.3, 30 pt, regular |

Ikonstorlek i bilden: 30 pt i gröna knappar (Tangentbord 32, Ljud av 29), 32–34 pt för Röst, Tillbaka och Hem, 34 pt för TV, 27 pt för Ström, 35 pt i flikraden. Gröna knappars ikoner har färgen #0A1A0D.

## Kompakt läge

Gäller när hela skärmens höjd inklusive säkra ytor är under 700 pt (t.ex. iPhone SE, 667 pt). Bredd och x-mått är oförändrade. Förankring som ovan: uppifrån, överbliven höjd under mediaraden.

| Element | Kompakt mått |
|---|---|
| Rubrikrad | Överkant = övre säker yta + 8 pt (28 pt från skärmens överkant på SE). Höjd 48. |
| Strömknapp | 48 × 48, centrerad i raden, ikon `power` 22 pt semibold. |
| TV-namn | 19 pt semibold, radhöjd 23. |
| Undertitel | 12 pt regular, radhöjd 16. |
| TV-knapp | 44 × 40, ikon `tv` 26 pt light. |
| Statusrad | 6 pt under rubrikraden, höjd 30. Prick 7 × 7, text 15 pt. |
| Kontrollyta | 8 pt under statusraden. Utfyllnad 12 pt upptill. 12 pt mellan sektionerna. |
| Kanal och Volym | 75 × 112, hörn 34. Halvor 75 × 44, etikett 24 pt hög, 13 pt bold. Chevroner 22 pt. |
| Meny, Inställningar, Ljud av, Tangentbord | 75 × 44, hörn 22, 24 pt lodrätt mellanrum. Ikoner 22 pt. |
| Styrkors | Knappar 89 × 64, hörn 22, kolumnavstånd 12, radavstånd 8. Chevroner 24 pt, "OK" 20 pt. |
| 123, Röst, Tillbaka, Hem | 60 × 52. "123" 26 pt, ikoner 24 pt. Centrerade i sin cell. |
| Mediarad | 75 × 44, hörn 22, 11 pt mellanrum. Ikoner 20 pt. |
| Flikrad | Oförändrad, 82 pt hög, underkant på nedre säker yta. |
| Bakgrund och glans | Oförändrade, skalas till skärmens storlek. |

På SE blir stapeln: rubrikrad 28–76, statusrad 82–112, översta sektionen 132–244, styrkors 256–464, mediarad 476–520, flikrad 585–667. Överbliven höjd 65 pt ligger mellan 520 och 585.

## Dynamiska texter

- TV-namn: hämtas från den anslutna TV:n.
- Statustext: hämtas från anslutningsläget.
- Undertitel "Tech Rabbit Remote", "Kanal", "Volym", "OK", "123" och flikarnas etiketter är fasta texter.
