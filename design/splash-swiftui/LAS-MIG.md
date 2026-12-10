# AI-Remote splash · SwiftUI (2026-12-10)

`AIRemoteSplash.swift` är splashen för TechRabbit AI-Remote, skriven i SwiftUI. Den är översatt från den låsta prototypen `TechRabbit AI-Remote Splash LAST 2026-12-10.dc.html` och från `react-native/TechRabbitSplash.tsx`. Inga värden är ändrade.

## Krav
- iOS 16 eller senare.
- Inga externa paket.

## Lägg in i Xcode
1. Lägg `AIRemoteSplash.swift` i appens mål.
2. Lägg `techrabbit-logo.png` i Assets och ge bilden namnet `techrabbit-logo`.
3. Lägg in typsnitten, registrera dem under `UIAppFonts` i Info.plist och kontrollera att PostScript-namnen stämmer:
   - BricolageGrotesque-ExtraBold
   - Archivo-SemiBold
   - Archivo-Bold

## Använd
```swift
AIRemoteSplash { /* byt till appens första skärm */ }
```
Splashen spelas en gång och anropar sedan closuren efter 4,65 s.

## Tidslinje (ms)
- 0–1110: bokstäverna stiger upp, en i taget med 70 ms mellanrum.
- 320 / 380: texten TechRabbit och logon tonas in.
- 2360: bokstäverna lyfter 30 px och faller 300 px, med 70 ms mellanrum.
- 3650: bakgrunden dras ihop mot mitten. Den gröna punkten blinkar till.
- 4650: onFinish.

## Kontrollpunkter mot prototypen
- **Perspektiv:** bakgrunden ska luta bort åt höger, som om man står till vänster om skärmen. Om lutningen går åt fel håll byter du tecken på vinkeln i `rotation3DEffect`. Ordet ska visas rakt framifrån.
- **Skuggor:** CSS och SwiftUI mäter oskärpa olika. CSS-värdena är halverade som radie. Justera bara om resultatet syns tydligt avvika från prototypen.

## Avvikelser från prototypen
- **Oskärpa i fart:** ersatt av en lätt vertikal sträckning, samma lösning som i React Native-versionen.
- **Kurvor:** prototypens kurvor är återskapade exakt som cubic-bezier.

## [SAKNAS]
- Logon med genomskinlig bakgrund. Den nuvarande filen har ljus bakgrund.
- Beslut om beteendet vid minskad rörelse. Koden visar ordet stilla i 1 s.
- Mörkt tema.
