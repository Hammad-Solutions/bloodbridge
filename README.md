# BloodBridge — Find blood donors and blood banks in Pakistan

BloodBridge is a Flutter app for finding nearby blood donors, blood banks, hospitals and NGOs in Pakistan. Search by blood group, city or distance, post a blood or platelet request, and track offers through donation confirmation. The directory works on the web, and this repository includes the Android app source.

**[Open the live app](https://bloodbridge-pk-7f43.web.app/)** · **[Download Android APK](https://github.com/Hammad-Solutions/bloodbridge/releases/download/v1.0.0/BloodBridge.apk)** · [Features](#features) · [Run locally](#run-locally) · [Data access and privacy](#data-access-and-privacy)

## Features

| Feature | What you can do |
| --- | --- |
| Find nearby donors | Filter by blood group, city, distance and donor availability. |
| Find blood banks in Pakistan | Browse 164 published listings across seven regions. Search by area and open a driving route preview from your current location or saved map pin. |
| Request blood or platelets | Set urgency, units, hospital and deadline. Manage sent and received requests and see how many units are still needed. |
| Coordinate a donation | Open accepted-offer chats from the Messages inbox and share open requests through WhatsApp. |
| Receive nearby alerts | Set a blood group, radius and urgency. Matching alerts and deadline reminders appear while the app is open. |

Directory entries are self-reported or drawn from published sources. The blood-bank catalog is a snapshot. A receiving medical team determines eligibility and blood compatibility.

## Built with

**Flutter and Dart** power the app. **Firebase Authentication**, **Cloud Firestore** and **Firebase Hosting** provide sign-in, requests, chat and web hosting. The maps use published OpenStreetMap data and an on-device Pakistan place index adapted from GeoNames.

## Run locally

Install Flutter 3.47 or newer and Node.js 22 or newer. The web, Android and iOS client identifiers belong to the BloodBridge Firebase project.

```bash
flutter pub get
flutter analyze
flutter test --dart-define=BLOODLINE_MAP_TILES=
flutter build web --no-web-resources-cdn
node server/local_preview.mjs
```

Open http://127.0.0.1:7341/. Browse as a guest or register, sign in, and complete your profile. Use the filters to search by name, city, role, blood group or distance.

## Data access and privacy

Firestore runs in Mumbai, India (asia-south1). Firebase Authentication handles email/password sign-in and password reset. Members can update their own private profiles after signing in. Firestore persistent caching is disabled.

Members can opt into a public listing and withdraw it from Profile. Personal profiles require a name, blood group, phone number and confirmed map pin. The member controls whether their name, blood group, phone and optional photo show on their public listing. Published donor counts are self-reported. Street addresses and account email stay private. Hospitals and NGOs can publish their office details directly. Existing accounts can edit their profiles to add missing details.

Signed-in donors can offer to donate on open requests or accept a private request. The requester manages offers under Sent. An accepted offer opens a private Firestore chat for the requester and donor. Both can block contact or submit reports, which project administrators can review in the `safetyReports` collection. The requester confirms the units received for each accepted offer. The card shows confirmed and remaining units, and the request is fulfilled once all units are confirmed.

Donors can publish time-limited availability and filter the directory for available donors. Nearby alerts match an exact blood group and radius, with separate emergency and normal switches and a pause setting. Matching uses the saved profile location and the hospital pin, with a labelled city estimate when necessary. New matches and 24-hour deadline reminders appear while the app is open.

Deadlines use Pakistan time. Expired requests drop out of the open board and remain under Sent, where the author can extend a deadline. Public board requests can be shared on WhatsApp. The share text contains the requirement, hospital, city, deadline and link. The link opens the request after sign-in, and sharing omits phone numbers. Set `BLOODBRIDGE_SHARE_URL` at build time if deploying to a different HTTPS host.

Type an address and city to suggest a pin, then review its position on the map before saving. Users can also set the pin directly or use their device location. The app looks up typed places locally using a compressed extract of public Pakistan place names adapted from [GeoNames](https://www.geonames.org/export/) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Place data covers mapped localities and some roads and landmarks. Move the suggested pin when the exact address is unavailable.

Near me calculates straight-line distance from the searching device's current location. The Filters panel also supports searching around a named area with an optional radius. Cards use actual coordinates, with city-centre estimates labeled for older listings that have no saved pin. Personal listings with a pin publish only its approximate area. OpenStreetMap tiles load for the visible map region.

The Blood Banks tab includes the [Punjab register](https://pbta.punjab.gov.pk/licensed_blood_banks), [Sindh Blood Transfusion Authority directory](https://sbta.gos.pk/), and [Islamabad Healthcare Regulatory Authority registry](https://ihra.gov.pk/registered-hces-list/). It also includes published locations from the [Fatimid Foundation](https://fatimid.org/contact-us/), [PPHI Sindh](https://www.pphisindh.org/home/news_slide.php?id=483), [Khyber Pakhtunkhwa Blood Transfusion Authority](https://bta.kp.gov.pk/), [KP Social Welfare Department](https://www.swkpk.gov.pk/specialhealthcare.php), [Balochistan Blood Transfusion Authority](https://bbta.gob.pk/about-us-2/), [PIMS](https://www.pims.gov.pk/islamabad-hospital.php), [Sundas Foundation](https://sundas.org/centers/islamabad), [AJK Central Blood Transfusion Service](https://ajkppra.gov.pk/uploadfiles/tenderdocuments/16434286294XNE3%20-%20Central%20Blood%20Transfusion%20Service.pdf), and [Shaheed Saif-Ur-Rahman Government Teaching Hospital](https://ssgth.gov.pk/services/). The bundled directory has coverage in every listed province and territory. It is a snapshot and does not track live stock or licence status.

The catalog also includes operator-published facilities at [Ayub Teaching Hospital](https://ath.gov.pk/blood-bank/), [Mardan Medical Complex](https://www.mmckp.gov.pk/specialities/speciality_details/pathology), and [Regional Blood Centre Kech](https://uot.edu.pk/news/2022/09/21/rbc-in-collaboration-with-turbat-university-arranged-a-blood-donation-camp-at-uot-wtzwb).

Distance uses campus coordinates from the [Punjab Information Technology Board](https://pitb.gov.pk/system/files/DC-15.pdf#page=83) where available, or a labelled GeoNames locality-centre estimate. The tab displays 10 cards at a time, with name and area search, province and territory filtering, and a radius filter. Selecting a search area changes the distance reference. Directions on blood banks, directory details, and requests open Google Maps in driving mode, using the current device location when available and falling back to the saved profile pin. A destination without a campus pin is sent to Maps by name and published address.

## Verification and handover

Firestore rules and the active request indexes live in `firestore.rules` and `firestore.indexes.json`. To repeat the isolated access tests:

```bash
npm install --prefix .bloodline-local/firebase-tools firebase-tools @grpc/grpc-js firebase @firebase/rules-unit-testing
node .bloodline-local/firebase-tools/node_modules/firebase-tools/lib/bin/firebase.js emulators:start --only auth,firestore --project demo-bloodbridge
node test/firestore_rules.mjs
```

The rules test uses only the local emulator. Use `--dart-define=BLOODBRIDGE_USE_EMULATORS=true` when building a web preview against those emulators.

Before accepting hospital data, the receiving hospital needs to confirm its data-residency and retention requirements, and approve the recovery and incident-response procedures. Production app-store signing and hospital ownership transfer are deployment steps for the authorized hospital operator.

## Feedback

If BloodBridge is useful to you, star the repository so you can find it again. Follow [Hammad Solutions on GitHub](https://github.com/Hammad-Solutions) for future projects and updates. If you report a problem, include the platform, steps to reproduce it and what you expected to happen. Keep personal contact details, patient information and exact addresses out of public reports.

## Licensing

Original BloodBridge code and associated documentation are available under the
[MIT License](LICENSE), subject to the [scope and third-party notices](LICENSING.md).
The MIT grant does not cover bundled directory data, fonts, or other third-party
material.
