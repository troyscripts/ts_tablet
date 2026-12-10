# TS Tablet

Gratis, open-source tablet voor FiveM (ESX, QBCore en Qbox) door TroyScripts.

TS Tablet is gebaseerd op [Sky Phone](https://github.com/sky-systems/sky_phone)
van Sky-Systems en valt net als het origineel onder **GPL-3.0**. Zie
[NOTICE.md](NOTICE.md) voor wat er is aangepast en wie de credits krijgt.
TS Tablet is geen officieel product van Sky-Systems.

## Installatie

1. Zet deze hele map als `ts_tablet` in je `resources`-map.
2. Importeer `sql/install.sql` (de tabellen heten `ts_tablet_*`).
3. Maak de items aan in je inventory: `ts_tablet`,
   `ts_tablet_sim_registered` en `ts_tablet_sim_anonymous`. De plaatjes staan
   in `config/images`. Voorbeelden voor ox_inventory staan in
   [PHONE_INSTALLATION_IMPORTANT.md](PHONE_INSTALLATION_IMPORTANT.md).
4. Zet `ensure ts_tablet` in je server.cfg, na `oxmysql` en je framework.
5. Pas `config/config.lua` aan, bijvoorbeeld `Config.Bridge.Locale` (standaard
   `nl`) en `Config.Bridge.CloudName` (standaard `TS Cloud`).

Meer details: [INSTALL.md](INSTALL.md).

## Samen met een telefoon (bijv. sky_phone)

De tablet kan naast een telefoon draaien. Custom apps (lb-phone, 17mov,
high-phone, qs-smartphone en yseries) komen dan op beide toestellen; de
telefoon zelf hoeft niet aangepast te worden. Apps die zich rechtstreeks bij
ts_tablet aanmelden (`exports['ts_tablet']:AddCustomApp`) zet de tablet ook op de
telefoon. Een script dat alleen voor sky_phone is gemaakt maar de telefoon-resource
laat instellen (zoals `jc_gym_app_sky`), zet je daarom op `ts_tablet`. Instellen gaat ingame via
`/tabletpanel` → *Custom Apps* → *Apps delen met telefoon*, of in
`Config.CustomApps.PhoneSync`. Volledige uitleg en checklist:
[README_SKY_PHONE.md](README_SKY_PHONE.md).

## FiveM Enhanced

De tablet werkt ook op FiveM Enhanced (`gta5enhanced`). De modellen voor
Enhanced staan in `stream_enhanced/`.

## Updates en changelog

Alle versies en wijzigingen staan op de TroyScripts changelog-site:
<https://troyscripts.github.io/troyscripts-changelog/scripts/ts_tablet/>

Bij het starten controleert de tablet daar of er een nieuwe versie is en meldt
dat in de serverconsole. Downloaden doe je via
[GitHub Releases](https://github.com/troyscripts/ts_tablet/releases/latest).
Wil je geen versiecheck, zet dan `Config.UpdateCheck.Enabled = false` in
`config/config.lua`.

## Mappen

- De hoofdmap is de FiveM-resource zelf.
- `docs/frontend/` — broncode van de interface (Vue + Vite).
- `docs/licenses/` — licenties van gebruikte pakketten.
- `docs/assets/` — bron van de itemafbeeldingen.
- `docs/UPSTREAM_*.md`, `docs/THIRD_PARTY_ASSETS.md` — originele documentatie
  van Sky Phone, ter referentie.

De map `docs` wordt niet door FiveM geladen; die is er alleen voor de broncode.

## Interface bouwen (alleen voor ontwikkelaars)

Nodig: Node.js 22. Een kant-en-klare versie staat al in `source/html`.

```
cd docs/frontend
npx pnpm@12.16.1 install
npx pnpm@12.16.1 build
```

Het build-script zet de gebouwde interface in `source/html` en werkt
`source/shared/config_default.lua` en `THIRD_PARTY_NOTICES.md` bij.

---

# TS Tablet (English)

Free, open-source FiveM tablet by TroyScripts, based on
[Sky Phone](https://github.com/sky-systems/sky_phone) by Sky-Systems and
licensed under GPL-3.0. See [NOTICE.md](NOTICE.md). Not affiliated with or
endorsed by Sky-Systems. The repository root is the resource; the frontend
source is in `docs/frontend` (build with `npx pnpm@12.16.1 build`).

Changelog and versions: <https://troyscripts.github.io/troyscripts-changelog/en/scripts/ts_tablet/>.
On start the resource checks that site for a newer version (disable with
`Config.UpdateCheck.Enabled = false`). Downloads:
[GitHub Releases](https://github.com/troyscripts/ts_tablet/releases/latest).
