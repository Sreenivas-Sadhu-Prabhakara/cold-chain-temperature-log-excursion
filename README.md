# Cold-chain temperature log with excursion proof

An offline Android/iOS app that replaces the paper temperature sheet on a reefer truck or a
cold-room door. The operator logs the gauge at every interval with a **photo of the gauge** and
a **location fix**; **excursions are flagged the moment they are logged**; and each trip or
shipment closes with a **tamper-evident cold-chain certificate** backed by a SHA-256 hash chain.

Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/) — open-source tools
for micro and small businesses in India and the Philippines.
Explainer site: <https://sreenivas-sadhu-prabhakara.github.io/cold-chain-temperature-log-excursion/>

## What it does

- **Trips.** One trip per truck run, shipment or cold-room batch: reference (LR / invoice /
  batch), vehicle or room, route, product, the temperature band (either side may be open, e.g.
  *at or below −18.0 °C*), the reading interval, and how long an excursion may last before it is
  a breach (default 0 — any excursion is a breach). These are sealed into the trip when it opens.
- **Readings.** The gauge value typed in tenths of a degree, a camera photo of the gauge
  (stored by SHA-256 fingerprint), a GPS fix (refused if a mock-location app is active), and an
  optional note. The **time is stamped by the phone on save** and cannot be typed. Readings are
  append-only: no edit, no delete.
- **Live flags.** An out-of-range value is flagged before saving and the trip stays red until a
  reading is back in range. "Next reading due" turns into "reading N min late" on the trip and the
  trip list.
- **Excursion analysis.** Consecutive out-of-range readings on the same side form one excursion,
  with its peak, an *observed* duration (first bad → first good reading) and a *worst-case*
  duration (last good reading before → first reading after). The verdict uses the worst case,
  because the log cannot show the shorter one. A jump straight from too warm to too cold is two
  excursions. An excursion still open at the last reading is always a breach.
- **Missed readings and clock changes.** Two readings more than 1.5 intervals apart (and a
  closing long after the last reading) are listed as missed; a reading stamped earlier than the
  one before it is listed as a clock change.
- **Statistics.** Min / mean / max and **mean kinetic temperature** (ICH Q1A(R2) term), using
  ΔH = 83.144 kJ/mol.
- **Certificate.** Plain text, shareable from the phone: verdict (`WITHIN LIMITS`, `REVIEW`,
  `EXCURSION`, `NO READINGS` or `LOG DOES NOT VERIFY`), excursions, gaps, every reading with
  photo fingerprint and location, the header / last-reading / seal hashes, and a final digest of
  the certificate's own text. Marked **PROVISIONAL** while the trip is open.
- **Readings CSV** with every field that went into each hash, so a customer can recompute the
  chain without this app.
- **Photo check.** Tapping a reading shows its photo and whether the file still matches the
  fingerprint in the log.

## Who it's for

Reefer transporters and their drivers, cold storages and cold-room operators, and distributors of
ice cream, frozen and chilled food, vaccines and other temperature-sensitive medicines in India and
the Philippines, who keep a paper temperature log today and have to answer to a customer, a
food-safety inspector or a pharma client's quality team.

## The named rules it implements

The app keeps the *records* these frameworks expect; it does not encode their limits. Every
temperature, interval and tolerance is a user-editable parameter on the trip.

| Rule / guidance | What it asks for (in the part this app touches) | Where in the app |
| --- | --- | --- |
| Food Safety and Standards Act, 2006 (India), and Schedule 4 of the FSS (Licensing and Registration of Food Businesses) Regulations, 2011 — general hygienic and sanitary practices | Food kept at safe temperatures during storage and transport, with records | Trip band, reading log, excursion flags, certificate |
| Republic Act No. 10611, Food Safety Act of 2013 (Philippines) | Food business operators responsible for safe handling through the chain | Same as above |
| FDA Philippines good distribution / storage practice for drug establishments | Temperature-controlled storage and transport of medicines, with records and excursion handling — **check the current FDA issuance** for the exact requirement | Pharma profiles, excursion list, certificate |
| WHO TRS No. 961 (2011), Annex 9 — Model guidance for the storage and transport of time- and temperature-sensitive pharmaceutical products | Temperature monitoring and records during storage and transport; excursions investigated | Interval checks, missed-reading list, excursion worst-case durations |
| ICH Q1A(R2) — mean kinetic temperature (definition) | A single derived temperature expressing the thermal challenge of a varying profile | `meanKineticTenths` in `lib/domain/analysis.dart`; ΔH = 83.144 kJ/mol default — product-specific values may differ, check current guidance |

The preset bands — frozen *≤ −18 °C*, chilled *0–5 °C*, pharma refrigerated *2–8 °C*,
controlled room *15–25 °C* — are common working figures offered as a starting point, **not**
quotations of any regulation. The product label, the customer contract and current rules decide.

## Install and run

Flutter 3.44 or newer (Dart 3.12).

```sh
flutter pub get
flutter run                 # on a connected phone or emulator

flutter test                # chain, excursion, certificate, storage and widget tests
flutter analyze
dart format --output=none --set-exit-if-changed .

flutter build apk --release # Android
flutter build ios --release # iOS, on a Mac with Xcode
```

Permissions: location (when in use) for the fix on each reading; the camera is opened through the
system camera app. Refuse either and readings are still saved — the certificate counts how many
have no photo or no location. The Android release build has no internet permission.

## Where the data is stored

One JSON file, `cold_chain_log.v1.json`, in the app's private documents folder, written atomically
(temporary file + rename). Gauge photos are kept beside it in `gauge_photos/<sha256>.jpg`. A file
that cannot be parsed is **renamed aside, never overwritten**, and the app says so. Nothing is
sent anywhere.

## Hash chain format (`cc1`)

Each record is one line; fields are joined by `|`; in free-text fields `\` `|` newline and CR are
escaped as `\\` `\|` `\n` `\r`. Times are UTC `YYYY-MM-DDTHH:MM:SSZ`; temperatures are integer
tenths of °C; locations are integer micro-degrees and metres. The stored hash is the lowercase hex
SHA-256 of the UTF-8 line.

```
cc1:trip|id=<id>|ref=<ref>|unit=<unit>|from=<from>|to=<to>|product=<product>|min=<tenths or ->;max=<tenths or ->|interval=<min>|tolerated=<min>|created=<utc>
cc1:reading|trip=<id>|seq=<n>|at=<utc>|t=<tenths>|photo=<sha256 or ->|geo=<lat_e6>,<lon_e6>,<acc_m> or -|note=<note>|prev=<previous hash>
cc1:close|trip=<id>|at=<utc>|count=<readings>|prev=<last reading hash>
```

The first reading's `prev` is the trip header hash. The CSV export carries every one of these
fields; `test/certificate_test.dart` recomputes the chain from the CSV alone.

## How the code is laid out

```
lib/
  domain/   pure Dart, no Flutter or plugin imports (a test enforces it)
    temperature.dart  parsing and formatting tenths of °C
    dates.dart        UTC log instants, offset-labelled display
    trip.dart         Limits, presets, GeoFix, Reading, Trip, LogBook + JSON
    chain.dart        canonical lines, SHA-256 chain, open/append/close, verify
    analysis.dart     excursions, missed readings, clock changes, MKT, verdict
    certificate.dart  certificate text with self-digest, readings CSV
  data/     JSON file store, camera + location wrapper
  ui/       screens
test/       unit tests per domain rule, storage tests, widget tests of the flow
docs/       the explainer site published with GitHub Pages
```

Dependencies, each doing something the app cannot do itself: `crypto` (SHA-256),
`image_picker` (camera), `geolocator` (location), `path_provider` (the app's private folder),
`share_plus` (system share sheet). No state-management, HTTP or analytics package.

## Scope and accuracy — what it does NOT do

- **No Bluetooth / Wi-Fi probe input yet.** The catalog entry mentions Bluetooth probes; probe
  protocols are vendor-specific and untestable without the hardware, so v1 is manual entry backed
  by a gauge photo. A probe adapter would feed the same `appendReading`.
- **Not a calibrated data logger.** Where a customer or rule requires a continuous, calibrated
  recorder, this does not replace it; it replaces the paper sheet.
- **Phone clock.** Times come from the phone. A clock set backwards between readings is flagged;
  a clock wrong all along is not detectable.
- **Tamper-evident, not tamper-proof.** The chain shows the stored log was changed afterwards; it
  cannot prove a reading was honest when typed, and someone with the phone could delete the app
  and its data. Share the certificate when the trip closes — the printed head hash is what pins
  the log.
- **MKT assumes evenly spaced readings**; missed readings bias it, and they are listed.
- **The certificate is self-issued** — not issued or endorsed by FSSAI, FDA Philippines or any
  authority. It does not decide whether goods are fit for sale; that is the product owner's call.
- **No sync, no backup, no alerts to anyone else, no push notifications.** One phone; flags show
  in the app. Trips cannot be deleted in v1 (append-only by design).
- **English-only interface.** Photos are not embedded in the shared certificate — only their
  fingerprints; send the photos separately if asked.

MIT licensed. See [LICENSE](LICENSE).
