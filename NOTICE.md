# NOTICE — TS Tablet

TS Tablet (`ts_tablet`) is a modified version of **Sky Phone** by Sky-Systems.

- Upstream project: https://github.com/sky-systems/sky_phone
- Based on upstream commit: `e8d3d0897d14264c5fc86c8a245f142e72504dff` (Sky Phone 1.6.1),
  with the fixes and features of Sky Phone 1.6.2, 1.6.3 and 1.7.0 merged in (0.2.0)
  and Sky Phone 1.8.0 (`21a28beb5416e09817c6f672ece71f289b6f460e`) merged in (0.2.4)
- Upstream license: GNU General Public License v3.0 (see `LICENSE`)
- This modified version is also licensed under GPL-3.0. The complete source
  code, including the frontend, is in this repository.

TS Tablet is not made, endorsed or supported by Sky-Systems. Please do not
ask Sky-Systems for support with TS Tablet.

## Changes made by TroyScripts (GPL-3.0 section 5a)

Started 2026-12-08:

- Renamed the resource, identifiers, database tables and UI text from
  `sky_phone` / Sky Phone to `ts_tablet` / TS Tablet.
- Removed the bundled KnoWay vehicle (`knowayest`) and its `data/*.meta`
  files. Its creator's terms do not allow paid or paywalled distribution, and
  it is not part of the GPL-3.0 work. The KnoWay app stays disabled unless a
  server configures its own vehicle model.
- Removed the `provide 'lb-phone'` (and other phone) aliases from the
  manifest, so TS Tablet can run next to a phone resource.
- Update check now uses the TroyScripts changelog site (api/versions.json) and can be turned off with Config.UpdateCheck.
- In-game configurator (admin panel) restyled to the TroyScripts house style; default device name is now "TS Tablet".
- Calculator: the basic mode uses full-width pill keys so all rows fit the landscape tablet screen.
- Tablet layout: landscape 1180x820 screen with a CSS bezel instead of the
  phone frame images, tablet is centred on screen, home screen grid 8x5
  with a 6-slot dock, hardware buttons on the top edge.
- Texts: "phone" changed to "tablet" in the English and Dutch locales,
  default language Dutch, and the Sky Cloud account renamed to a configurable
  name (`Config.Bridge.CloudName`, default "TS Cloud").

- Prop and animation: the base-game tablet (`prop_cs_tablet`) in the left
  hand with a tablet idle animation; empty transition clips are skipped. The
  Sky Phone prop model (`stream/phone_prop`) was removed.

- Own commands and key so it can run next to a phone: `/tstablet`,
  `/tabletpanel`, `/tablettestdata`, `/tabletfliptokverify`,
  `/tabletpicstagramverify`, default key F3.

- Built-in Apex Scriptz adapter (`source/bridge/server/finance_apex.lua`):
  `Banking.Provider = "apex"` and `Billing.Provider = "apex"`.

- 0.2.0: merged the Sky Phone 1.6.2-1.7.0 changes (message/notification
  fixes, Companies work screen, camera push-to-talk notice, Qbox CDN and
  custom media providers, FiveM Enhanced support with `stream_enhanced/`),
  keeping the tablet layout and styling.
- 0.2.0: running next to a phone (`Config.CustomApps.PhoneSync`): compat apps
  are shown on the tablet and mirrored to the phone (e.g. sky_phone) without
  changing the phone resource. See `README_SKY_PHONE.md`.
- 0.2.4: merged the Sky Phone 1.8.0 changes (standalone mode without a
  framework or inventory, automatic company open/close on duty, Sky Voice for
  calls and radio, no-signal notices in Phone and Messages, SIM icons served
  from the resource, database bridge on oxmysql exports), keeping the tablet
  layout, wording and the `ts_tablet` names.
- 0.2.4: renamed the streamed cell tower models to `ts_tablet_cell_*` (files and
  archetype names in `ts_tablet_cell_towers.ytyp`) and the phone-prop model names to
  `ts_tablet_prop*`, so the tablet never shares model names with sky_phone. Saved
  Phone Configurator settings with the old tower names are migrated at startup.

## Third-party components

- Frontend packages: see `THIRD_PARTY_NOTICES.md` and `docs/licenses/`.
- Inter font: SIL Open Font License 1.1 (`INTER-LICENSE.txt`).
- Images, sounds and other artwork come from the upstream project. Their
  licensing is described in the upstream notices; check before replacing or
  reusing them elsewhere.
