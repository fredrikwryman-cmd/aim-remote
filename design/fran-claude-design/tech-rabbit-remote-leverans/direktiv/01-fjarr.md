# Byggdirektiv 01 · Fjärr (Touch)

Facit: `skarmar/fjarr-ljus.png`, `skarmar/fjarr-mork.png`. Mått i pt för 390 × 844. Värden finns även i `tokens.json`. Ikonstorlek anges som ikonruta (bredd = höjd) i pt; välj SF Symbols-storlek så att symbolen fyller rutan som på bilden.
Samma layout i ljust och mörkt tema; bara färger, skuggor och bakgrund skiljer.

## Lager
1. Bakgrund enligt `bakgrund/BAKGRUND.md`, under hela skärmen inklusive safe areas.
2. Ingen panelyta bakom knapparna. Bakgrunden syns rakt igenom.
3. Innehållet börjar direkt under övre safe area.

## Header (höjd 52)
- Padding vänster 22, höger 25. Element i rad, vertikalt centrerade, gap 15.
- **Ström:** cirkel 55 × 55, radiell toning `strom_yta`, kant 1 pt, skugga `strom`. SF Symbol `power`, 27 pt, semibold, färg `strom_ikon` (röd). Röd i båda teman.
- **TV-namn:** den anslutna TV:ns namn, hämtas från anslutningen (aldrig fast text). 21 semibold, `text_primar`, en rad, trunkeras med "…". Under: "Tech Rabbit Remote", 13 regular, `text_sekundar`.
- **TV-symbol:** SF Symbol `tv`, ikonruta 34 pt, regular, `ikon`, högerställd, tryckyta 48 × 44. Öppnar TV och anslutning.

## Statusrad (höjd 34, 8 under header)
- Padding vänster 26, höger 24.
- **Ansluten** (som på bilden): prick 7 × 7 `status_ansluten_prick`, gap 10, text "Ansluten" 16 regular `status_ansluten_text`. Ingen knapp.
- **Inte ansluten:** prick `status_ej_ansluten_prick`, text "Inte ansluten" 13 regular `status_ej_ansluten_text`. Högerställd knapp "Anslut": 76 × 30 (mörk) / 80 × 34 (ljus), helt rundad, yta `anslut_yta`, kant `anslut_kant`, text 16 medium `anslut_text`. Utökad tryckyta 8 pt runt om.

## Knappområde
- x 11 till 380, 11 under statusraden. Padding topp 20, sidor 16,5. Tre sektioner i kolumn med 18 mellan.

### Sektion 1: toppgrid (höjd 133, 4 kolumner à 75, gap 12)
| Kolumn | Innehåll |
|---|---|
| 1 | **Kanal**: grön pill 75 × 133, radie 38. Överst tryckyta 75 × 52 med `chevron.up`, mitten etiketten "Kanal" (14 bold, `touch_ikon`, 27 hög, ej tryckbar), nederst tryckyta 75 × 52 med `chevron.down` |
| 2 | Två gröna knappar 75 × 47, radie 24, vertikalt gap 29: överst `list.bullet.rectangle`, under `gearshape` |
| 3 | Samma: överst `speaker.slash`, under `keyboard` |
| 4 | **Volym**: som Kanal, etikett "Volym" |
Ikonrutor på gröna knappar: lista och kugghjul 30 pt, mute 29 pt, tangentbord 32 pt, vikt semibold, färg `touch_ikon`. Chevrons i Kanal/Volym: 30 pt, bold.

### Sektion 2: styrkors (3 × 3, kolumner 89, kolumngap 30,5, rader 86, radgap 12, centrerat)
| | Vänster | Mitten | Höger |
|---|---|---|---|
| Rad 1 | "123" (text 30 regular, `text_primar`, ingen yta) | grön 89 × 86 `chevron.up` | `mic` 32 pt (ingen yta) |
| Rad 2 | grön `chevron.left` | grön "OK" (22 bold, `touch_ikon`) | grön `chevron.right` |
| Rad 3 | `arrow.left` 34 pt (ingen yta) | grön `chevron.down` | `house` 34 pt (ingen yta) |
- Gröna styrkorsknappar: radie 26, chevrons 30 pt bold.
- Knappar utan yta: färg `ikon`, vikt regular, tryckyta 60 × 60 centrerad i cellen.

### Sektion 3: media (4 gröna knappar 75 × 49, radie 25, gap 11, centrerat)
`backward`, `play`, `pause`, `forward`, ikonruta 30 pt, semibold (paus bold), `touch_ikon`.

## Grön Touch-knapp
- Toning `touch_knapp` uppifrån och ned. Kant 1 pt `touch_kant`. Inre topplinje 1,5 pt och inre bottenlinje 2 pt enligt tokens. Skugga `touch_knapp` (olika per tema).
- Nedtryckt: skala 0,96, toningen 6 % mörkare, skuggan halveras; in 70 ms, ut 140 ms, easeOut.
- Inaktiv (t.ex. TV inte ansluten): opacitet 0,38, ingen skugga, ingen rörelse.
- Ingen glöd i något läge.

## Flikfält (höjd 66, ovanför nedre safe area)
- Ingen container. Två flikar à halva bredden, padding vänster 12, höger 10.
- Fjärr: `appletvremote.gen4.fill` 28 pt (aktiv) / `appletvremote.gen4` (inaktiv). Inställningar: `slider.horizontal.3` 28 pt.
- Etikett 13 pt, aktiv semibold `flik_aktiv`, inaktiv medium `flik_inaktiv`. Glyf till text 3.
- Aktiv flik: understrykning 40 × 3, radie 1,5, `flik_aktiv`, 4 under etiketten.

## VoiceOver
Ström "Slå på eller av TV:n", TV-symbol "TV och anslutning", Anslut "Anslut till TV", Kanal "Nästa kanal" / "Föregående kanal", Volym "Höj volymen" / "Sänk volymen", lista "Öppna menyn", kugghjul "TV:ns inställningar", mute "Stäng av ljudet", tangentbord "Öppna tangentbord", 123 "Sifferknappar", mikrofon "Röststyrning", styrkors "Upp", "Vänster", "Bekräfta", "Höger", "Ned", "Gå tillbaka", "Till startsidan", media "Föregående", "Spela", "Pausa", "Nästa". Etiketterna "Kanal" och "Volym" är dolda för VoiceOver.

## Andra skärmstorlekar
- Höjd under 700 pt (375 × 667): bara vertikala mått krymps: sektionsgap 12, små knappar 44 hög med gap 16, styrkorsrader 64, media 44, header 48 (ström 48). Bredder och tryckytor ändras inte.
- 430 × 932: knappområdet behåller 390-måtten, centreras horisontellt (max bredd 369). Extra höjd fördelas lika ovanför och under knappområdet.

## Ikoner
Bara SF Symbols. Inga egna ikoner.
