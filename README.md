# Sampada (सम्पदा)

Sampada is a bilingual (English and Nepali) team project for discovering Nepal's heritage sites, including temples, stupas, palaces, durbar squares, monuments, museums, and monasteries. This Flutter client pairs with the [Sampada database repository](https://github.com/rokayaprabin11-dev/Sampada_database) and a private Django REST backend.

## Features

- **Home:** Browse featured heritage sites and cultural events, then open discovery and search flows.
- **Heritage:** Search and filter heritage sites, view site details, and browse a district's published sites.
- **Map:** Explore heritage locations on a map, inspect nearby sites, and view routes.
- **Districts:** Search and filter districts, including Kathmandu Valley and districts with the most sites.
- **Events:** Browse cultural events, view event details, and access event-related actions.
- **Guides:** Discover guides, read profiles and reviews, and request a guided tour; guides can also manage their listing.
- **Bookings:** View and manage guide bookings, booking details, and live trip tracking.
- **Bookmarks:** View and filter saved heritage sites.
- **Downloads:** View downloaded heritage content and its offline availability.
- **Reviews:** Read guide reviews and write a review for a booking.
- **Messages:** View booking conversations with guides or tourists and continue a chat.
- **Notifications:** Review, filter, and mark notifications as read.
- **Payments:** View direct-to-guide payment details, submitted payment claims, history, and receipts.
- **Profile:** Manage profile and account settings, preferences, and visit history.
- **Help:** Search help topics, FAQs, troubleshooting, safety information, and support options.
- **Legal:** Read the app's privacy policy and terms.
- **Onboarding:** View the introductory heritage slides, choose English or Nepali, and continue into the app.
- **Auth:** Register or sign in with email or Google, and request a password reset.

## Tech stack

- **State and dependency injection:** Provider, get_it
- **Networking:** Dio, dio_cache_interceptor
- **Offline storage:** sqflite, shared_preferences, flutter_secure_storage
- **Maps and location:** flutter_map, flutter_map_marker_cluster, geolocator, geofencing_api
- **Firebase:** firebase_core, firebase_auth, firebase_messaging, firebase_performance, cloud_firestore
- **Localisation:** flutter_localizations, intl, nepali_utils, and ARB translation files in `lib/core/localization`
- **Code generation:** Freezed, build_runner

## Architecture

The application code is organized under `lib/`:

| Directory | Purpose |
| --- | --- |
| `core/` | Shared app foundations such as constants, networking, services, utilities, localisation sources, and shared providers. |
| `data/` | Data models, entities, local and remote data sources, and repository implementations. |
| `features/` | Feature-oriented modules; the current feature module contains the auth presentation provider entry point. |
| `presentation/` | Screens, app navigation, and reusable presentation widgets. |
| `providers/` | App state providers used by screens and other app layers. |
| `generated/` | Generated localisation Dart classes. |

For details on automatic heritage refresh behavior and notification preferences, see [Auto Sync & Notification Preferences](docs/auto_sync.md).

## Getting started

### Requirements

The Dart SDK constraint in `pubspec.yaml` is `>=3.2.0 <4.0.0`; use a Flutter SDK release that includes a compatible Dart SDK.

### Install dependencies

```sh
flutter pub get
```

### Configure the backend URL

`ApiEndpoints.baseUrl` is defined in [`lib/core/network/api_endpoints.dart`](lib/core/network/api_endpoints.dart). At runtime, the app reads the `API_BASE_URL` Dart define; if it is not supplied, it defaults to `https://sampada-backend-8svi.onrender.com/api/v1`.

To point the app at another backend, pass its API base URL when running:

```sh
flutter run --dart-define=API_BASE_URL=https://<your-backend-host>/api/v1
```

Use the base URL expected by the Django REST API; the app appends its endpoint paths to this value.

### Configure Firebase

Each developer should configure their own Firebase project. For Android, add that project's `google-services.json` at `android/app/google-services.json`, or run `flutterfire configure` for the Firebase project and platforms being used. Do not copy Firebase configuration from another developer's setup.

### Regenerate generated files

After changing an ARB translation file, regenerate localisations with:

```sh
flutter gen-l10n
```

The ARB source directory, English template, and generated output directory are configured in [`l10n.yaml`](l10n.yaml).

To regenerate Freezed code:

```sh
dart run build_runner build --delete-conflicting-outputs
```

### Run the app

```sh
flutter run
```

## Supported platforms

This repository includes Flutter platform folders for Android (`android/`), Web (`web/`), and Windows (`windows/`).

## Tests

Existing tests:

- `test/widget_test.dart` — starter counter widget smoke-test scaffold.
- `test/data/heritage_repository_cache_test.dart` — cache-only and remote-first heritage repository behavior.
- `test/core/services/bs_calendar_service_test.dart` — Nepali calendar year rollover and AD/BS conversion round trips.
- `test/providers/auto_sync_provider_test.dart` — auto-sync decisions and preference persistence.

Run the test suite with:

```sh
flutter test
```

## Screenshots

Suggested screenshots to capture before adding images here:

- Onboarding, showing the language selector.
- Home screen with featured sites and events.
- Heritage search results and a heritage site detail.
- Heritage map with site markers.
- District list or district detail.
- Events list and an event detail.
- Guide profile and booking flow.
- Downloads or bookmarks screen.
- A second-language view to demonstrate Nepali localisation.

## Team and credits

TODO: Add the team members' names and GitHub profile links.

## License

TODO: Add the project license and include a `LICENSE` file.
