# Radio Atlas 1.3.0 — Google Play listing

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

## Full description (2225/4000 characters)

```text
Find radio frequencies across the United States, even without an internet connection. Radio Atlas includes approximately 947,000 frequency records covering all 50 states, the District of Columbia, and 3,143 counties. It is designed for scanner listeners, amateur radio operators, and software-defined radio (SDR) users.

SEARCH BY STATE AND COUNTY
Search by agency, callsign, city, or frequency. Browse public safety, business, aviation, marine, broadcast, weather, amateur radio, and other services. Save the channels you use most as favorites.

SEE TRANSMITTERS ON THE MAP
View clustered transmitter locations on USGS Topo or Esri Street, Dark, and Satellite maps. Use your optional device location or drop a pin to calculate distance, bearing, and estimated signal range.

TAKE YOUR CHANNELS OFFLINE
The frequency catalog is included with the app. Save county or state packs, cache USGS map tiles for offline use, and manage storage on your device. Turn on Strict Offline Mode to block all network requests from the app.

PREPARE PRESETS FOR YOUR RADIO
Generate programming files for CHIRP, Uniden Sentinel, Whistler EZ Scan, DMR, SDR#, and SDR++. Import your own CSV, JSON, CHIRP CSV, or SQLite frequency files into the app.

PRIVATE BY DESIGN
No ads, no accounts, no analytics, and no tracking. Your favorites, imported files, and location stay on your device. If you load or download maps online, USGS or Esri receives standard map tile requests.

MAKE IT YOURS
Choose from six themes, including Sunset Glass, Aqua Glass, pure-black, and light options. Animations pause when your device's reduced-motion setting is enabled.

ABOUT THE DATA
Frequency and geographic data come from public sources, including the FCC, NOAA/National Weather Service, OurAirports, HearHam, and the US Census Bureau. Radio Atlas is an independent app and is not affiliated with or endorsed by these organizations.

Radio Atlas is a reference tool. It does not receive or transmit radio signals. Frequency data is a snapshot and may be incomplete or out of date. Signal ranges are estimates; do not rely on this app for emergency communications or navigation. The first launch needs about 400 MB of free storage to set up the included catalog.
```

## Category and tags

- **App or game:** App
- **Recommended category:** Tools. The app is a utility for looking up frequencies and creating radio presets.
- **Alternative category:** Maps & Navigation, if emphasizing the transmitter map and location-based discovery.
- **Suggested tags (Google Play allows up to five):** Maps, Navigation, Outdoor activities, Reference, Tools. Choose the closest available options from Play Console's predefined tag list; custom tags cannot be entered.
- **Price:** Free
- **Ads:** No
- **In-app purchases:** No

## Contact and support

| Field | Value |
| --- | --- |
| Developer name | Luke Stuart |
| Support email | `support@appversed.com` |
| Phone | Leave blank, or use `[SUPPORT_PHONE]` if desired |
| Website | https://appversed.com/radio-atlas/ |
| Support / issue tracker | https://github.com/luckystu28/radio-atlas/issues |
| Privacy policy URL | https://appversed.com/radio-atlas/privacy.html |

The privacy policy is prepared in `docs/privacy.html` and `docs/privacy.md`, and is available on the App Versed website at https://appversed.com/radio-atlas/privacy.html. The Radio Atlas product page is at https://appversed.com/radio-atlas/.

## Store graphics

| Asset | File in `docs/store/assets/` |
| --- | --- |
| App icon, 512 × 512 | `icon-512.png` |
| Feature graphic, 1024 × 500 | `play-feature-graphic.png` |
| Phone screenshots, 1080 × 1920 (9:16) | `screenshot-01-explore.png`, `screenshot-02-detail.png`, `screenshot-03-appearance.png`, `screenshot-04-offline-packs.png`, `screenshot-05-presets.png`, `screenshot-06-daylight.png` |

The screenshots show the Radio Atlas 1.3.0 interface with the approved Sample 2 glass waves. They were rendered directly from the app at 9:16 using the bundled catalog for Pennsylvania and Delaware. Upload them in filename order.

## Data Safety questionnaire

Reference: [Google Play Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469).

| Question | Proposed answer |
| --- | --- |
| Privacy policy | https://appversed.com/radio-atlas/privacy.html |
| Does your app collect or share any of the required user data types? | **No**, on the basis described below. The developer collects no user data. See the map tile note before submitting. |
| Location: approximate location | Not collected by the developer. Optional coarse location is processed ephemerally in memory on the device. |
| Location: precise location | Not collected by the developer. Optional fine location is processed ephemerally in memory on the device. |
| Personal info (name, email, user IDs, address, phone, etc.) | Not collected or shared. No user accounts. |
| Financial info | Not collected or shared. No payments or in-app purchases. |
| Health and fitness | Not collected or shared. |
| Messages | Not collected or shared. |
| Photos and videos | Not collected or shared. |
| Audio files / voice recordings | Not collected or shared. The app does not use the microphone. |
| Files and docs | Not collected or shared. The user selects files to import locally or chooses a destination for an export. |
| Calendar, contacts | Not collected or shared. |
| App activity, web browsing, app info and performance, device or other IDs | Not collected or shared by the developer. No analytics, advertising, or crash-reporting SDKs. |
| Is all of the user data collected by your app encrypted in transit? | Not applicable if answering No to collection. All map tile requests and catalog update checks and downloads use HTTPS; cleartext traffic is disabled. |
| Do you provide a way for users to request that their data is deleted? | Not applicable in the Data Safety form if no data is collected. Users can delete local packs and map data in the app, or clear app storage / uninstall. |
| Does the app allow users to create an account? | No. Account deletion URL: not applicable. |
| Independent security review | No. |
| Advertising ID / data sold or used for advertising | No. |

### Data Safety rationale and item to confirm

- Google Play does not require disclosure of data that is accessed and processed only on the device. Radio Atlas uses location only to show the user's position, sort and filter nearby frequencies, and calculate distance, bearing, and estimated range. The app does not request background location.
- When Strict Offline Mode is off, browsing maps or downloading offline map packs sends HTTPS requests to USGS (`basemap.nationalmap.gov`) or Esri (`server.arcgisonline.com`). Those servers receive the user's IP address, requested tile coordinates, and the app's User-Agent. The app never attaches GPS coordinates. Strict Offline Mode blocks these requests.
- Starting with 1.4.0, when Strict Offline Mode is off, the app automatically contacts GitHub (`github.com/luckystu28/radio-atlas` release downloads) over HTTPS at startup to check for and download catalog updates. GitHub and the download servers it redirects to receive the user's IP address and standard request information such as the requested file and User-Agent. No GPS coordinates, favorites, imported records, or account identifiers are sent, and the developer does not receive these requests. Strict Offline Mode blocks them. Include this request when confirming the Data Safety answers below.
- **Confirm before submitting:** Google's definition of collection includes data transmitted by the app to third-party servers, even when the developer does not receive it. Google also says that location inferred from IP addresses can count as location data. We cannot verify how long USGS and Esri retain their request logs, so those requests should not be assumed to be ephemeral. If Play Console or the developer considers the map requests reportable, use the conservative alternative below instead of **No**.

**Conservative alternative for map tile requests**

| Field | Answer |
| --- | --- |
| Does your app collect or share any of the required user data types? | Yes |
| Data types | Location → Approximate location. Consider Precise location as well if treating high-zoom tile requests as precise. Optionally App activity → App interactions or Other user-generated content only if the requested map areas are considered app activity. |
| Collected or shared | Collected. Treat as shared if USGS/Esri process the requests for their own purposes; otherwise, if classified as service providers acting only for the developer, mark collected only. Map browsing and pack downloads are initiated by the user, but ordinary map loading is not preceded by a separate consent prompt. |
| Processed ephemerally | No, unless the providers confirm that requests are processed only in memory and retained no longer than the request. |
| Required or optional | Users can choose whether this data is collected (Strict Offline Mode). |
| Purpose | App functionality only. No advertising, analytics, personalization, or account management. |
| Encrypted in transit | Yes, HTTPS. |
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
| Does the app contain ads? | No |
| Does the app provide unrestricted access to the internet or a web browser? | No. Network access is limited to map tiles and downloading catalog updates from GitHub. |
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
| Advertising ID | No, the app does not use an advertising ID. |
| App access / sign-in | All functionality is available without special access or login. |
| Background location | Not requested |
| Foreground location | Used only for the optional map and nearby-frequency features described above. |
| App signing | New apps use Google Play App Signing. The prepared bundle is signed with a new upload key, not the debug key used for earlier sideloaded test APKs. |

## Notes for Play reviewers

Radio Atlas works offline after installation. The first launch unpacks the included frequency catalog and needs about 400 MB of free storage. Choose a state or county in Explore to search channels, or open Map to see transmitters. The map asks for optional location permission; denying it still allows browsing and dropping a pin. Presets can be generated and saved from Import & Settings → Radio preset generator. Strict Offline Mode in Import & Settings blocks all network requests. No login is required.
