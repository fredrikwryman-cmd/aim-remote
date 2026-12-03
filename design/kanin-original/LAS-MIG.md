# TechRabbit Remote V2: din originalkanin

Öppna **Preview/TechRabbit-Original.html** i Chrome eller Edge. Dra kaninen, använd reglagen eller klicka på **Spela rörelsetest**. Allt fungerar lokalt, utan server. Reglagen simulerar den lutning som i appen kommer från telefonens sensorer.

Den här versionen använder originalbildens faktiska färgpixlar på framsidan. Djupkartan ger nos, kinder och öron volym när de lutar. En uppskattad mörk returyta stänger nätet på sidorna och baktill. Framsidan är referensens bild, medan sidornas och baksidans form inte kan verifieras från en frontal referens. Inga nya ansiktsdrag har ritats.

## SwiftUI: lägg in i V2

1. Lägg till båda filerna i **iOS/** i samma V2-appmål där kaninen ska visas. Om du redan lagt in det tidigare paketet, ersätt de tidigare filerna i V2. Behåll versionen som används i den stabila fjärren orörd.
2. Lägg till **Preview/TechRabbit-Original.html** under **Copy Bundle Resources** för V2. HTML-filen innehåller geometri och bild och behöver inte de andra modellfilerna för att fungera. Det tidigare USDZ-paketet används inte här.
3. Använd komponenten i en avgränsad yta som inte överlappar kontrollerna visuellt. Den fångar inga tryck.

```swift
@State private var recenterID = 0

TechRabbitTiltView(isActive: true, recenterID: recenterID)
    .frame(width: 180, height: 190)
```

Ändra `recenterID` för att nollställa mot nuvarande hållning. Vid Minska rörelse visas kaninen stilla. Modellen och den ursprungliga bildens färger renderas på samma sätt i demot och i appens lokala WebKit-vy. Core Motion och dämpningen används i iOS-komponenten; ingen nätanslutning behövs. **Inget befintligt appbygge har ändrats.**

**Kontroll på fysisk iPhone:** Bygg V2, luta i alla riktningar inklusive diagonalt, kontrollera neutralställning, transparent bakgrund, Minska rörelse samt att fjärrknapparna fortsätter fungera. Varken SwiftUI-bygget eller sensorsvaret är verifierat på iPhone från den här arbetsmiljön.

## Modell och källunderlag

- `Modell/TechRabbit-Original.glb`: djupgenererat skal med UV-mappat original för Blender och annan programvara. Eftersläpningen på öronen drivs av appen/demot och är inte en förinspelad GLB-animation.
- `Modell/Original-UV.png`: originalets färgpixlar med en transparensmask från djupkartan.
- `Kalla/Referenser/`: exakt de två bildfilerna som användes som geometri- och färgunderlag.
- För att återskapa: installera Python-paketen Pillow, NumPy, SciPy, contourpy och triangle, och kör `python Kalla/build_original.py Kalla/Referenser/Kanin-original.png Kalla/Referenser/Kanin-djup.jpg` från den här katalogen.

API-referenser: [Apple: WKWebView](https://developer.apple.com/documentation/webkit/wkwebview), [Apple: Core Motion](https://developer.apple.com/documentation/coremotion/cmdevicemotion).
