# Radio Atlas Privacy Policy

Last updated: December 30, 2026

Radio Atlas, developed by Luke Stuart, is an offline-first app for exploring US radio frequencies. This policy explains how the app handles information on your device and the network requests it makes to display maps and update the frequency catalog.

In short: Radio Atlas has no telemetry, no analytics, no crash reporting, no ads, and no user accounts. The developer does not collect or sell your personal information.

## Information stored on your device

Radio Atlas comes with approximately 947,000 frequency records (947,531 in version 1.3.0). The frequency catalog, your favorites, imported frequency files, offline packs, cached map tiles, locally saved preset exports, and app settings are stored locally on your device. The app processes them there and does not upload this information to the developer.

You can import frequency files by choosing a file in the system file picker. The app reads the file you select and stores the imported records locally.

You can copy a frequency or preset to your clipboard, save a preset locally, or use **Export / share** to choose where to save a preset. Only you initiate these actions. If you export a file to another app or a cloud storage provider, or paste content from your clipboard elsewhere, that destination handles the copy under its own policies.

Android may back up app data through your device's backup settings, which are controlled by you and your device. The developer does not receive those backups.

## Location

Location access is optional. When you open the map, Radio Atlas may ask for approximate (coarse) or precise (fine) location permission. If you allow it, the app reads your location while you use the app.

Your location is used solely on your device to show your position on the map, sort and filter nearby frequencies, and calculate distance, bearing, and estimated signal range. The app keeps your GPS location in memory while it is running. It never sends your GPS location to the developer or to any analytics server, and it does not request background location access.

You can deny or revoke location permission in your device settings and still use Radio Atlas. You can browse by state and county or drop a pin on the map without sharing your location.

## Optional map requests

Strict Offline Mode is off by default. When it is off and you browse a map or download map tiles for an offline pack, Radio Atlas uses HTTPS to retrieve any requested map tiles that are not already cached:

- **USGS National Map** (`basemap.nationalmap.gov`) provides Topo maps and the map tiles downloaded with offline packs.
- **Esri ArcGIS** (`server.arcgisonline.com`) provides Street, Dark, and Satellite maps.

These are standard HTTP(S) tile requests. The map provider receives your IP address, the tile coordinates (zoom level and the map grid position), the Radio Atlas User-Agent (`RadioAtlas/1.1 (com.radioatlas.radio_atlas)`), and other standard request information. Radio Atlas does not attach your GPS coordinates or any account identifier to these requests. However, the requested tile area, together with your IP address, can indicate which geographic area you are viewing, including the area around your location if you have centered the map on it.

The developer does not receive these requests. USGS and Esri handle them under their own policies: [USGS website policies](https://www.usgs.gov/office-of-the-director/privacy-policies) and [Esri privacy policy](https://www.esri.com/en-us/privacy/overview). Downloaded tiles are cached on your device so they can be shown again without another request.

If an Esri tile is unavailable, the app may request the corresponding USGS Topo tile instead.

## Catalog updates

Starting with Radio Atlas 1.4.0, when Strict Offline Mode is off, the app automatically contacts GitHub over HTTPS at startup to check for a newer frequency catalog. You can also run this check manually from Settings. If a newer catalog is available, the app downloads it from GitHub, verifies its checksum, and stores it on your device. The update keeps your favorites and imported records.

GitHub and the download servers it redirects to receive your IP address and standard request information, such as the requested file and User-Agent. These requests do not attach your GPS coordinates, favorites, imported records, or any account identifier. The developer does not receive these requests. GitHub handles them under the GitHub Privacy Statement. If the update check or download fails, the app continues to use the catalog already on your device.

## Strict Offline Mode

Turn on **Strict Offline Mode** in **Import & Settings** to block all outbound network requests from Radio Atlas, including requests for map tiles and catalog updates. The app then uses the frequency catalog and any map tiles already stored on your device. This setting is saved on your device and remains in effect until you turn it off.

Strict Offline Mode applies to Radio Atlas itself. It does not control separate actions you take outside the app, such as saving an exported file to a cloud provider or opening a website yourself.

## Data sources

The bundled catalog is compiled from public data before the app is released. Radio Atlas does not contact these data providers while you use the app.

- **Federal Communications Commission (FCC)**: Universal Licensing System (ULS), FM and AM broadcast data, and standard channel allocations.
- **NOAA / National Weather Service (NWS)**: NOAA Weather Radio transmitters and the counties they serve.
- **OurAirports**: airport, tower, ATIS, and navigation beacon frequencies.
- **HearHam**: amateur radio repeaters and nodes.
- **US Census Bureau**: state and county names, centers, and boundaries.
- Additional nationwide channels from CISA's National Interoperability Field Operations Guide and the US Coast Guard.

Some public records identify licensed radio stations, including callsigns and organization or station names. This information is part of the published source data; Radio Atlas does not collect it from app users. None of these organizations endorses Radio Atlas.

More details are available in the [Radio Atlas data sources](https://github.com/luckystu28/radio-atlas/blob/main/DATA_SOURCES.md).

## Deleting your information

You can remove favorites, delete offline packs, and remove cached data using the controls in the app. To delete all information Radio Atlas stores on your device, clear the app's storage in Android settings or uninstall the app. Files you copied, exported, or backed up outside the app must be removed separately from those destinations. Because the developer does not store your app data or provide user accounts, there is no developer-held account or personal data to delete.

## Children

Radio Atlas is a general-audience reference tool. It is not directed specifically at children, and it does not collect personal information from children or any other users.

## This privacy policy page

This page contains no analytics, advertising, or tracking scripts. If you read it on GitHub Pages, or contact us through GitHub or email, the service you use may process standard technical information under its own privacy policy.

## Changes to this policy

If Radio Atlas changes how it handles information, this policy will be updated and the date at the top will change.

## Contact

- Email: [support@appversed.com](mailto:support@appversed.com)
- GitHub Issues: [https://github.com/luckystu28/radio-atlas/issues](https://github.com/luckystu28/radio-atlas/issues)

GitHub Issues are public. Please do not post personal information there.
