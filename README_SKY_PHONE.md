# ts_tablet naast sky_phone

ts_tablet draait samen met sky_phone. Apps die zich aanmelden via de compat-exports
(`lb-phone`, `17mov_Phone`, `high-phone`, `qs-smartphone`, `yseries`) verschijnen op
**beide** toestellen.

## Hoe het werkt

1. **Verdeling van de compat-exports** (`source/bridge/phones/shared.lua`, sky_phone blijft
   ongewijzigd): FiveM vraagt bij `exports['lb-phone']:AddCustomApp(...)` aan alle resources wie
   de export afhandelt. De laatste die antwoordt wint, en die volgorde hangt af van de
   resource-namen, niet van de startvolgorde. Daarom:
   - **niet-app-exports** (meldingen, bellen, openen, nummers, camera) laat de tablet aan de
     telefoon zolang die draait;
   - **app-exports** (lijst `TsTabletCompatibility.AppExports`): de tablet onthoudt welke resource
     de export opvraagt en zet hem een tik later voor die resource alsnog op de tablet. Elke
     volgende aanroep komt dan bij de tablet;
   - ging de **eerste aanmelding** van een app toch naar de telefoon, dan geeft de tablet de
     startsignalen van die telefoon opnieuw (`onResourceStart`/`onClientResourceStart` met
     `lb-phone`, `17mov_Phone:Client:Ready`, high-phone-snapshot). Apps die zich daarop opnieuw
     aanmelden (het standaardpatroon van lb-apps), komen dan via de tablet op beide toestellen.
   - Meldt een app zich daarna nog steeds niet bij de tablet, dan staat er na ±5 seconden een
     gele melding in F8: `De app van '<resource>' ... staat alleen op de telefoon`.
2. **Spiegelen** (`source/bridge/phones/client/core.lua`): elke app die de tablet goed
   registreert, geeft hij door aan sky_phone via de adapter-exports van de telefoon. Daarbij
   gaat de echte eigenaar (de app-resource) mee:
   - `AddCustomAppFromAdapter` / `UpdateCustomAppFromAdapter` / `RemoveCustomAppFromAdapter`
   - `SendCustomAppMessageFromAdapter`, `OpenCustomAppFromAdapter`,
     `CloseCustomAppFromAdapter`, `CloseActiveCustomAppFromAdapter`

   Herstart sky_phone, dan geeft de tablet na 1 seconde alle bekende apps opnieuw door.
3. **Apps die alleen voor sky_phone zijn gemaakt** (`source/bridge/phones/client/sky_native.lua`,
   sinds 0.2.1): scripts zoals de speedcam-app van sky_policejob of `jc_gym_app_sky` (Iron Pulse)
   roepen `exports['sky_phone']:AddCustomApp(...)` aan. De tablet neemt ook deze exports per app
   over (`AddCustomApp`, `UpdateCustomApp`, `RemoveCustomApp`, `SendCustomAppMessage`,
   `SendAppMessage`, `SendCustomAppNotification`, `OpenCustomApp`, `CloseCustomApp`), zet de app op
   de tablet met het script als eigenaar en via de adapter-exports ook op sky_phone.
   - Ging de eerste aanmelding toch direct naar sky_phone, dan geeft de tablet het startsignaal
     `onClientResourceStart` met `sky_phone` en `sky_phone:client:apiReady` opnieuw (geen
     `onResourceStart`, zodat sky_phone zelf niet opnieuw opstart). Meldt het script zich dan via
     de tablet aan, dan staat de app op beide toestellen. Daarna geeft de tablet de exports van dat
     script terug aan sky_phone, zodat de telefoon precies blijft werken zoals zonder tablet.
   - Serverberichten (`SendCustomAppMessage` op de server van sky_phone) komen via het net-event
     `sky_phone:custom-app:message` ook bij de tablet-kopie.
   - Heeft de tablet zelf geen server-policy voor zo'n app, dan leent hij die van sky_phone
     (`GetCustomAppPolicy` / `HasCustomAppPermission`, `source/bridge/phones/server/sky_native.lua`).
     Eigen tablet-policies gaan voor.
   - Delen uitzetten (of een andere telefoon kiezen) geeft alle scripts terug aan de telefoon.
     De tablet-kopie blijft staan tot het script of de tablet herstart.
4. **Controle bij het starten** (`client/lifecycle.lua`): sky_phone telt niet als botsing.
   Draait er daarnaast nog een andere telefoon (bijvoorbeeld lb-phone), dan komt de melding
   `Compatibility collision`.

## Ingame config: apps delen met de telefoon

In `/tabletpanel` van de tablet → **Phone configurator** → **Custom Apps** → **Apps delen met telefoon**
(`Config.CustomApps.PhoneSync`):

| Veld | Standaard | Betekenis |
|---|---|---|
| `Enabled` | aan | Aan: elke compat-app komt op tablet **en** telefoon. Uit: apps alleen op de tablet. |
| `PhoneResource` | leeg | Naam van de telefoon-resource. Leeg = convar `ts_tablet:phoneResource`, anders `sky_phone`. |
| `ReplayStartSignals` | aan | Kwam een app eerst alleen op de telefoon, dan startsignalen opnieuw geven zodat hij zich ook bij de tablet aanmeldt. Uit: alleen een melding in F8. |

Een wijziging werkt meteen, zonder herstart: uitzetten haalt de gedeelde apps van de telefoon,
aanzetten (of een andere telefoon kiezen) zet ze er weer op.

## Wat in sky_phone is aangepast (opnieuw doen na een sky_phone-update!)

Een sky_phone-update overschrijft deze wijzigingen. Doe ze daarna opnieuw:

| Bestand in sky_phone | Regel | Moet zijn |
|---|---|---|
| `config/config.lua` | `Config.CustomApps` → `TrustedAdapters` | `TrustedAdapters = { ts_tablet = true },` |
| `source/shared/config_default.lua` | `CustomApps` → `TrustedAdapters` | `TrustedAdapters = { ts_tablet = true },` |

**Ingame config:** gebruik je de ingame config van sky_phone, controleer dan onder
*Custom Apps → Vertrouwde Adapters* dat `ts_tablet` op **aan** (true) staat. De ingame
waarde gaat vóór `config.lua`.

## Checklist na een sky_phone-update

1. Zet de twee regels uit de tabel hierboven terug (of zet `ts_tablet` aan in de ingame config).
2. Controleer `ts_tablet` in de ingame config (Vertrouwde Adapters = aan).
3. Kijk of sky_phone deze dingen nog heeft. ts_tablet leunt erop:
   - de client-exports `AddCustomAppFromAdapter`, `UpdateCustomAppFromAdapter`,
     `RemoveCustomAppFromAdapter`, `SendCustomAppMessageFromAdapter`,
     `OpenCustomAppFromAdapter`, `CloseCustomAppFromAdapter`,
     `CloseActiveCustomAppFromAdapter` (in `source/client/public_api.lua`);
   - `Config.CustomApps.TrustedAdapters` als lijst met resource-naam → `true`.

   Zijn die hernoemd, pas dan `source/bridge/phones/client/core.lua` in ts_tablet aan
   (zoek naar `call_phone(`).
4. Laat de startvolgorde in je server.cfg zo: `ensure sky_phone` vóór `ensure ts_tablet`,
   en beide vóór de app-resources.
5. Herstart de server en controleer:
   - in F8 staan geen `Compatibility collision`-meldingen en geen gele melding
     `staat alleen op de telefoon`;
   - een compat-app (bijvoorbeeld een lb-app) staat op telefoon én tablet en opent op allebei;
   - in F8 staat **geen** melding `sky_phone weigert apps van de tablet`. Zie je die wel,
     dan staat `ts_tablet` niet in TrustedAdapters.

## Andere naam voor de telefoon-resource

Heet de telefoon niet `sky_phone`, vul dan in de ingame config van de tablet bij
**Apps delen met telefoon** → `PhoneResource` de naam in. Of zet in server.cfg:

```
setr ts_tablet:phoneResource "naam_van_de_telefoon"
```

De ingame waarde gaat vóór de convar. Zet in die telefoon `ts_tablet` ook in TrustedAdapters.

## Overgenomen uit sky_phone 1.6.2 – 1.7.0 (2026-12-09)

ts_tablet is gebaseerd op sky_phone 1.6.1. Deze Lua-fixes zijn overgenomen:

- 1.6.2: Feather-melding bij een nieuwe post (`server/feather.lua`, `server/phone.lua`
  `NotifyAccountDevices` accepteert nu een lijst, locale `feather.notifications.post`);
  sms-meldingen blijven staan als het bereik nog niet is bijgewerkt (`signalVerified` in
  `server/messages.lua`, `server/companies.lua`, `client/notifications.lua`);
  PMA Voice push-to-talk blijft werken met de camera open (`client/focus.lua`).
- 1.6.3: Companies-inbox: meldingen voor alle bevoegde medewerkers, ook bij een gesloten
  toestel en bij antwoorden op niet-toegewezen verzoeken (`server/companies.lua`).
- 1.7.0: SkyPic ruimt verlopen berichten/stories/spotlights op in batches van 250 (`server/skypic.lua`).
- Kleine fixes: `gsub` met `%` in namen (`client/notifications.lua`), `onResourceStop`-check
  (`server/finance_providers.lua`), lokale variabele in `server/logging_media.lua`.

Tweede ronde (2026-12-09), uit sky_phone 1.7.0 (broncode `sky_phone-dev`):

- **FiveM Enhanced / Lua 5.5:** `games { 'gta5', 'gta5enhanced' }` in `fxmanifest.lua`,
  `response["global"]` in `server/logging.lua` (`global` is een gereserveerd woord in Lua 5.5),
  en `stream_enhanced/` met de Enhanced-zendmasten. Telefoon-prop en KnoWay gebruikt de tablet niet.
- **Media-providers:** FiveManage, Qbox CDN of een eigen FiveManage V3-compatibele provider
  (`config/media.lua` → `Provider`, `Qbox`, `Custom`; ingame: Phone configurator → Media).
  Bij het starten krijgt `ts_tablet_media` automatisch de kolom `upload_provider`.
  Webhook-optie `CameraPhotoImageOnly` (camerafoto's zonder logtekst).
- **Teksten:** nieuwe locale-sleutels in alle talen samengevoegd (NL vertaald);
  Companies: `directory.categories`, `work.queue` en `work.settingsTitle` bijgewerkt.
- **Tablet-UI (`docs/frontend`):** Companies-inbox/werkplek (`CompaniesApp.vue`,
  `CompanyRequestRow.vue`, `stores/companies.ts`), microfoonmelding bij de camera,
  uploads via de gekozen provider, providerkeuze en webhook-optie in het adminpanel,
  Feather-post- en sms-meldingen die de juiste post/chat openen.
  Tablet-eigen layout (formaat, frame, startscherm, kleuren adminpanel) is bewust niet overschreven.

**Let op:** de UI-wijzigingen staan alleen in de broncode. Ze werken pas ingame na een
nieuwe frontend-build (`cd docs/frontend`, `pnpm install`, `pnpm build`), die `source/html/`
opnieuw maakt.

## Bekende beperkingen

- Start een app-resource **tussen** sky_phone en ts_tablet in en roept die meteen een
  compat-export aan, dan komt die app alleen op de telefoon. Houd de startvolgorde aan.
- Een app die zich maar één keer aanmeldt en niet reageert op een nieuw startsignaal, blijft
  alleen op de telefoon (F8 meldt welke). sky_phone biedt geen manier om zijn lijst met apps
  op te vragen, dus de tablet kan zo'n app niet zelf ophalen.
- Herstart je alleen ts_tablet, herstart dan ook de app-resources: zij onthouden de export van
  de vorige tablet-run.
- Een sky_phone-app waarvan de eerste aanmelding direct naar sky_phone ging, krijgt op de tablet
  daarna geen updates of clientberichten meer van het script (die gaan weer naar de telefoon).
  Serverberichten komen wel aan. Herstart ts_tablet en daarna het script om het opnieuw te proberen.
- Het opnieuw gegeven startsignaal `onClientResourceStart` met `sky_phone` bereikt alle scripts
  die daarop wachten. Die melden zich opnieuw aan; dubbele aanmeldingen weigert sky_phone met een
  waarschuwing in F8, dat kan geen kwaad.
- Andere compat-exports dan apps, zoals telefoon open/dicht, nummers, gesprekken, meldingen
  en camera, gaan naar de telefoon zolang die draait; alleen zonder telefoon handelt de tablet ze af.
