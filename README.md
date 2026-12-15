# TLOM Client — Flutter

Native Player Client for the TLOM platform: `/api/v1` backend and Keycloak realm.
Targets: Linux, Windows, Android, plus iOS and macOS (configured, never compiled).

The Linux client is installed independently of the server with `./install.sh`: it builds the Flutter bundle
(or installs from a prebuilt package) and adds a desktop entry, without touching Java, PostgreSQL or Keycloak.
The server is a separate application installed from the workspace root (`TLOM-server`).

## Requirements

| Target  | Host    | Needs |
|---------|---------|-------|
| Linux   | Linux   | Flutter 3.50+, clang, cmake, ninja, GTK 3, libsecret |
| Android | any     | Flutter, Android SDK 36, JDK 21 (**not GraalVM**: its `jlink` breaks the Gradle build) |
| Windows | Windows | Flutter, Visual Studio 2022 "Desktop development with C++" **+ C++ ATL** component |
| macOS / iOS | macOS | Flutter, Xcode, CocoaPods |

Flutter does not cross-compile desktop targets: each desktop binary must be built on its own OS.

## Install (Linux)

```sh
./install.sh                  # system-wide in /usr/local (sudo only to copy files)
./install.sh --local          # per-user in ~/.local, no sudo
./install.sh --prefix=DIR     # custom prefix
./install.sh --bundle         # build dist/tlom-client-<version>-linux-<arch>/ + .tar.gz
./install.sh -U               # uninstall (same --local/--prefix as the install)
```

Useful options: `--no-build` reuses `build/linux/<arch>/release/bundle`; `--dry-run` prints the plan.
Optional server defaults passed as `--dart-define`: `TLOM_API_URL`, `TLOM_OIDC_AUTHORITY`,
`TLOM_OIDC_CLIENT_ID`, `TLOM_DEV_TOOLS` (read from the environment when running the installer).
Installed files: `<prefix>/bin/tlom-client`, `<prefix>/lib/tlom-client/`, desktop entry and icon under
`<prefix>/share/`. A bundle produced by `--bundle` contains `install.sh`, so it installs without Flutter.

## Build

```sh
tool/build.sh                 # Linux bundle (tar.gz) + Android APK → dist/
tool/build.sh linux           # one target only
```

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_windows.ps1   # on Windows → dist\*.zip
```

`tool/ci/github-windows.yml` is a ready-to-copy GitHub Actions workflow for the Windows build (never run yet).

Apple (on a Mac): `flutter build macos --release`, `flutter build ipa --release` (set your signing team in Xcode first).
On macOS, if saving the session fails, add the `keychain-access-groups` entitlement in `macos/Runner/*.entitlements`
(needs a signing identity); without it the app still works but asks to sign in at every start.

The Android release is signed with the **debug key** (fine for sideloading, not for a store): configure a real
`signingConfig` in `android/app/build.gradle.kts` before publishing.

## Server configuration

Precedence: value saved from the login screen ("Server settings") → environment variable (desktop only) →
`--dart-define` at build time → built-in default.

| Name | Default |
|------|---------|
| `TLOM_API_URL` | `http://localhost:8080/api/v1` (Android: `http://10.0.2.2:8080/api/v1`) |
| `TLOM_OIDC_AUTHORITY` | `http://localhost:8180/realms/tlom` (Android: host `10.0.2.2`) |
| `TLOM_OIDC_CLIENT_ID` | `tlom-flutter` |
| `TLOM_DEV_TOOLS` (dart-define only) | `false`; `true` shows the database reset |
| `TLOM_OIDC_LOOPBACK_PORT` (dart-define only) | `18081`; must match the redirect URI registered in Keycloak |

Example against a local server started with `tlomctl start`:

```sh
TLOM_API_URL=http://127.0.0.1:18080/api/v1 TLOM_OIDC_AUTHORITY=http://127.0.0.1:8180/realms/tlom \
  build/linux/x64/release/bundle/tlom_client
```

Phones need a server reachable on the network and a Keycloak issuer that matches the authority URL the phone uses
(`localhost` on the server is not `10.0.2.2`/LAN IP on the phone: configure Keycloak's hostname accordingly).
Cleartext HTTP is allowed on Android and Apple builds for self-hosted servers; use HTTPS in production.

## Keycloak client

The app signs in as the public client **`tlom-flutter`** (Authorization Code + PKCE):

- desktop: system browser + loopback redirect `http://127.0.0.1:18081/callback`;
- Android / iOS / macOS: AppAuth with redirect `it.tlom.client:/oauthredirect`.

New realms get the client from `TLOM-server/src/main/resources/tlom-realm.json`. Keycloak never re-imports an
existing realm, so register it once on running installations (the server's `tlomctl` launcher does this automatically on start):

```sh
tool/register_keycloak_client.sh --keycloak http://localhost:8180   # asks for the admin password
```

## Development

```sh
flutter test                                   # unit + widget tests (fake backend from test/fixtures/server.json)
TLOM_SHOTS=/tmp/shots flutter test --update-goldens test/app_test.dart   # also writes a PNG of every screen
TLOM_E2E=1 flutter test test/e2e               # against a real stack; see the header of live_server_test.dart
```

Translations and the manual are the canonical JSON assets `assets/i18n/{en,it}.json` and `assets/manual.json`:
edit them directly here (key/placeholder parity between locales is enforced by `test/i18n_test.dart`).
Keys that exist only in the native app live in `nativeMessages` (`lib/i18n/messages.dart`).
