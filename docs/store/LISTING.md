# Radio Atlas 1.4.2 — Google Play listing

Draft for Google Play only. Nothing in this document has been submitted or published. Default language: English (United States), en-US. Package: `com.radioatlas.radio_atlas`.

Copy only the contents of each text block into Play Console.

## App name (27/30 characters)

```text
Radio Atlas: US Frequencies
```

## Short description (71/80 characters)

```text
Offline US radio frequencies by state and county, with maps and presets
```

## Full description (3054/4000 characters)

```text
Find radio frequencies across the United States, even without an internet connection. Radio Atlas offers a downloadable catalog of approximately 947,000 frequency records covering all 50 states, the District of Columbia, and 3,143 counties. It is designed for scanner listeners, amateur radio operators, and software-defined radio (SDR) users.

SEARCH BY STATE AND COUNTY
Search by agency, callsign, city, or frequency. Browse public safety, business, aviation, marine, broadcast, weather, amateur radio, and other services. Combine multiple states, counties, services, bands, and signal modes with multi-select filters. Save the channels you use most as favorites. Radio Atlas remembers your last view, search, filters, and map position on your device; you can turn this off in Settings.

SEE TRANSMITTERS ON THE MAP
View clustered transmitter locations on the USGS Topo map. Use your optional device location or drop a pin to calculate distance, bearing, and estimated signal range.

TAKE YOUR CHANNELS OFFLINE
Nationwide channels are built in. On first launch, choose the states you need and download them from the project's GitHub releases for offline use. Add or remove states later on the Offline tab, cache USGS map tiles, and manage storage on your device. The setup screen shows the estimated download and storage size.
Choose how Automatic catalog updates work: Off, Wi-Fi only (default), or Wi-Fi + mobile data. The app checks at startup for updates to downloaded states, and Check now lets you check manually. Turn on Strict Offline Mode to block all network requests from the app.

PREPARE PRESETS FOR YOUR RADIO
Use the dedicated Presets tab to generate, save, and export programming files for CHIRP, Uniden Sentinel, Whistler EZ Scan, DMR, SDR#, and SDR++. Import your own CSV, JSON, CHIRP CSV, or SQLite frequency files into the app.

PRIVATE BY DESIGN
No accounts, no analytics, and no tracking. Your favorites, imported files, and location stay on your device. If you download state data or load maps online, GitHub or USGS receives standard download requests, which include your IP address.

MAKE IT YOURS
Choose from six themes, including Sunset Glass, Aqua Glass, pure-black, and light options. Animations pause when your device's reduced-motion setting is enabled.

ABOUT THE DATA
Sources: FCC (fcc.gov), NOAA/National Weather Service (weather.gov), OurAirports (ourairports.com), HearHam (hearham.com), US Census Bureau (census.gov), CISA, US Coast Guard, and USGS (usgs.gov). Radio Atlas is an independent app and is not affiliated with, endorsed by, or representing any government agency or data provider. Source code (GPL-3.0): github.com/luckystu28/radio-atlas.

Radio Atlas is a reference tool. It does not receive or transmit radio signals. Frequency data is a snapshot and may be incomplete or out of date. Signal ranges are estimates; do not rely on this app for emergency communications or navigation. Before using the app, you are asked to agree to the Terms of Use, which remain available offline under Settings > About.
```

## App size (internal reference; not Play listing text)

| Build | Size |
| --- | --- |
| 1.4.2 arm64 APK | About 11.8 MB |
| 1.4.1 Android App Bundle (AAB) | 72.7 MB |
| 1.4.2 Android App Bundle (AAB) | About 64 MB (approximate, from a pre-release size-check build). **[Confirm with the final signed 1.4.2 release AAB.]** |

Downloaded states use additional storage on the device. The first-launch setup screen shows the estimated download and storage size for the selected states.

## Category and tags

- **App or game:** App
- **Recommended category:** Tools. The app is a utility for looking up frequencies and creating radio presets.
- **Alternative category:** Maps & Navigation, if emphasizing the transmitter map and location-based discovery.
- **Suggested tags (Google Play allows up to five):** Maps, Navigation, Outdoor activities, Reference, Tools. Choose the closest available options from Play Console's predefined tag list; custom tags cannot be entered.
- **Price:** Free
- **In-app purchases:** No

## Contact and support

| Field | Value |
| --- | --- |
| Developer name | App Versed |
| Support email | `support@appversed.com` |
| Phone | Leave blank, or use `[SUPPORT_PHONE]` if desired |
| Website | https://appversed.com/radio-atlas/ |
| Support / issue tracker | https://github.com/luckystu28/radio-atlas/issues |
| Privacy policy URL | https://appversed.com/radio-atlas/privacy.html |
| Terms of Use URL | https://appversed.com/radio-atlas/terms.html |

The 1.4.2 privacy policy is prepared on the `privacy-1.4.2` branch of the App Versed website repository and will be available at https://appversed.com/radio-atlas/privacy.html when that branch is published with the release. The Radio Atlas product page is at https://appversed.com/radio-atlas/.

## Store graphics

| Asset | File in `docs/store/assets/` |
| --- | --- |
| App icon, 512 × 512 | `icon-512.png` |
| Feature graphic, 1024 × 500 | `play-feature-graphic.png` |
| Phone screenshots, 1080 × 2400 | `screenshot-01-explore.png`, `screenshot-02-filters.png`, `screenshot-03-map.png`, `screenshot-04-detail.png`, `screenshot-05-presets.png`, `screenshot-06-first-launch.png` |

The screenshots show the Radio Atlas 1.4.2 interface: Explore with results, the Filters sheet, the Map with USGS Topo tiles, channel details, the Presets tab, and the first-launch state picker. They were rendered directly from the 1.4.2 app code using downloaded catalog data for Pennsylvania and Delaware and actual USGS Topo map tiles. Upload them in filename order.

## Data Safety questionnaire

Reference: [Google Play Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469).

| Question | Proposed answer |
| --- | --- |
| Privacy policy | https://appversed.com/radio-atlas/privacy.html |
| Does your app collect or share any of the required user data types? | **No data collected** (decided by Luke, Dec 30, 2026). GitHub catalog downloads and USGS map tile requests are standard network requests; the developer collects no user data. The privacy policy discloses that GitHub and USGS receive the IP address and the requested file or tile. |
| Location: approximate location | Not collected by the developer. Optional coarse location is processed on the device. Remember last view and filters may save the map center on the device, including when the map is centered on the user's location; this saved view is not uploaded. |
| Location: precise location | Not collected by the developer. Optional fine location is processed on the device and never transmitted. If the map is centered on the user's location, Remember last view and filters may save that map center locally. |
| Personal info (name, email, user IDs, address, phone, etc.) | Not collected or shared. No user accounts. |
| Financial info | Not collected or shared. No payments or in-app purchases. |
| Health and fitness | Not collected or shared. |
| Messages | Not collected or shared. |
| Photos and videos | Not collected or shared. |
| Audio files / voice recordings | Not collected or shared. The app does not use the microphone. |
| Files and docs | Not collected or shared. The user selects files to import locally or chooses a destination for an export. |
| Calendar, contacts | Not collected or shared. |
| App activity, web browsing, app info and performance, device or other IDs | Not collected or shared by the developer. No analytics or crash-reporting SDKs. |
| Is all of the user data collected by your app encrypted in transit? | Not applicable if answering No to collection. All map tile requests and catalog update checks and downloads use HTTPS; cleartext traffic is disabled. |
| Do you provide a way for users to request that their data is deleted? | Not applicable in the Data Safety form if no data is collected. Users can delete downloaded states and map data in the app, or clear app storage / uninstall. |
| Does the app allow users to create an account? | No. Account deletion URL: not applicable. |
| Independent security review | No. |

### Data Safety rationale and item to confirm

- Google Play does not require disclosure of data that is accessed and processed only on the device. Radio Atlas uses location only to show the user's position, sort and filter nearby frequencies, and calculate distance, bearing, and estimated range. The app does not request background location.
- **Remember last view and filters** is on by default and stores the current tab, search text, filters, map center, and zoom locally on the device. Turning it off in Import & Settings deletes the saved view. Acceptance of the Terms of Use is also stored locally as a terms version.
- When Strict Offline Mode is off, browsing the USGS Topo map or downloading offline map packs sends HTTPS requests to USGS (`basemap.nationalmap.gov`). USGS receives the user's IP address, requested tile coordinates, and the User-Agent `RadioAtlas/1.1 (com.radioatlas.radio_atlas)`. The app never attaches GPS coordinates.
- When the user downloads states on first launch or adds a state later, and when the app checks for catalog updates, the app contacts GitHub (`github.com/luckystu28/radio-atlas` release downloads) over HTTPS. GitHub and the download servers it redirects to receive the user's IP address, the requested file, and the Dart runtime User-Agent (`Dart/3.14 (dart:io)` in 1.4.2).
- **Automatic catalog updates** can be Off, Wi-Fi only (default), or Wi-Fi + mobile data. Automatic checks run at startup, after the Terms are accepted and setup is complete, and update downloaded states. **Check now** runs a manual check. If separate state files are unavailable, the app falls back to the full catalog archive on GitHub.
- No GPS coordinates, favorites, imported records, saved views, or account identifiers are sent, and the developer does not receive these requests. Strict Offline Mode blocks all network requests.
- The **No** answer above treats the IP address and requested file or tile as ordinary HTTP request metadata: the developer never receives them or uses them to determine location, and GPS never leaves the device.
- **Decision (Dec 30, 2026): No data collected.** For the record, the December 30, 2026 pre-launch legal and Google Play policy review recommends the conservative alternative below. Google's definition of collection includes data transmitted by the app to third-party servers, even when the developer does not receive it, and location inferred from IP addresses can count as location data. Tile coordinates and IP addresses together can indicate the area the user is viewing. We cannot verify how long GitHub and USGS retain their request logs, so those requests should not be assumed to be ephemeral.

**Conservative alternative (Legal) — considered and not chosen, for reference only**

| Field | Answer |
| --- | --- |
| Does your app collect or share any of the required user data types? | Yes |
| Data types | Location → Approximate location |
| Collected or shared | Collected, not shared, treating GitHub and USGS as service providers or infrastructure that deliver the requested files. If GitHub or USGS are considered to process the requests for their own purposes, also mark it as shared. Automatic update checks are not initiated by the user each time. |
| Processed ephemerally | No, unless the providers confirm that requests are processed only in memory and retained no longer than the request. |
| Required or optional | Users can choose whether this data is collected. Strict Offline Mode blocks all requests, state downloads happen when the user picks states, and automatic updates can be turned off. |
| Purpose | App functionality only. No analytics or account management. |
| Encrypted in transit | Yes, HTTPS. |
| Deletion | Yes. Users can email support@appversed.com and can clear app storage or uninstall. GitHub's and USGS's own logs are outside the developer's control. |
| GPS location | Still not transmitted; no declaration needed for on-device GPS. |

Exports made through the system file picker are specific user-initiated transfers. Support emails and public GitHub issues are also initiated by the user outside the app.

## Content rating (IARC)

Category: **Utility, Productivity, Communication, or Other** (not a game). Use `support@appversed.com` for the IARC contact email.

Expected rating: **ESRB Everyone / PEGI 3**, subject to the rating issued by IARC.

| Question | Answer |
| --- | --- |
| Does the app contain violence, blood, or gore? | No |
| Does the app contain sexual content or nudity? | No |
| Does the app contain profanity or crude humor? | No |
| Does the app contain drugs, alcohol, or tobacco references? | No |
| Does the app contain gambling or simulated gambling? | No |
| Does the app contain horror or fear-inducing content? | No |
| Does the app promote discrimination or hate? | No |
| Can users interact, communicate, or exchange content with other users? | No |
| Does the app contain or distribute user-generated content to other users? | No. Imported files remain private on the user's device. |
| Does the app share the user's current location with other users? | No |
| Does the app allow digital purchases or in-app purchases? | No |
| Does the app provide unrestricted access to the internet or a web browser? | No. Network access is limited to USGS map tiles and downloading state data and catalog updates from GitHub. |
| Does the app download or open user content from the internet? | No |

The catalog includes public safety, marine, aviation, and weather channel names as neutral reference information.

## Other Play Console declarations

| Declaration | Proposed answer |
| --- | --- |
| Target audience and content | Select ages **13–15, 16–17, and 18 and over**, or include younger groups only if intentionally targeting children. Radio Atlas is a general-audience utility and is not designed specifically for children. Recommended: 13 and over. |
| Appeals to children unintentionally | No |
| Government apps | No. The app uses public government data but is independently developed. |
| Financial features | None |
| Health apps | No health features |
| News app | No |
| App access / sign-in | All functionality is available without special access or login. |
| Background location | Not requested |
| Foreground location | Used only for the optional map and nearby-frequency features described above. |
| App signing | New apps use Google Play App Signing. The prepared bundle is signed with a new upload key, not the debug key used for earlier sideloaded test APKs. |

## Notes for Play reviewers

Radio Atlas requires no account or login. All functionality is available without special access.

1. **Terms of Use.** On first launch, a **Before you start** screen blocks entry to the app. It has **Agree and continue** and **Exit** buttons. Tap **Terms of Use** to read the full terms offline, or **Privacy Policy** to open the privacy policy. Tap **Agree and continue** to proceed. The accepted terms version is stored on the device, and the notice appears again only if the terms version changes. Existing users upgrading from an earlier version see it once. The full terms are also available under Settings > About.
2. **First-launch state picker.** The **Choose your offline states** screen needs an internet connection to download states from GitHub. Select one or more states and tap **Continue**; the screen shows the download and estimated storage size. Without internet, the screen shows **Needs internet for first setup**, with options to retry or **Continue with nationwide channels only**. You can add more states later on the **Offline** tab.
3. **Explore and map.** The bottom tabs are Explore, Map, Presets, Offline, and Settings. In Explore, search or open **Filters** to select multiple states, counties, services, and bands. The Map tab shows USGS Topo maps and asks for optional location permission; denying it still allows browsing and dropping a pin. The **Presets** tab generates, saves, and exports radio programming files.
4. **Catalog updates.** In Settings, **Automatic catalog updates** offers Off, Wi-Fi only (default), and Wi-Fi + mobile data. Automatic updates check at app start for downloaded states. **Check now** checks manually.
5. **Testing offline.** After downloading at least one state and opening its area on the map to cache map tiles, enable **Strict Offline Mode (Zero API Calls)** in Settings, or turn on the device's airplane mode. Then search channels, open channel details, view the cached map, and generate presets. These all work offline. **Remember last view and filters**, on by default in Settings, restores the previous tab, filters, search, and map position after the app is closed and reopened.

To repeat the first-launch flow, clear the app's storage in Android settings before reopening it.
