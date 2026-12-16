# TLOM Client — Flutter

Native Player Client for the TLOM platform: `/api/v1` backend and Keycloak realm.
Targets: Linux, Windows, Android, plus iOS and macOS (configured, never compiled).

The Linux client is installed independently of the server with `./install.sh`: it builds the Flutter bundle
(or installs from a prebuilt package) and adds a desktop entry, without touching Java, PostgreSQL or Keycloak.
The server is a separate application installed from the workspace root (`TLOM-server`).

## Requirements

| Target  | Host    | Needs |
|---------|---------|-------|
| Linux   | Linux   | FVM (Flutter 3.50.3), clang, cmake, ninja, GTK 3, libsecret |
| Android | any     | FVM (Flutter 3.50.3), Android SDK 36, JDK 21 (**not GraalVM**: its `jlink` breaks the Gradle build) |
| Windows | Windows | FVM (Flutter 3.50.3), Visual Studio 2022 "Desktop development with C++" **+ C++ ATL** component |
| macOS / iOS | macOS | FVM (Flutter 3.50.3), Xcode, CocoaPods |

Flutter does not cross-compile desktop targets: each desktop binary must be built on its own OS.

## Development setup (FVM)

Flutter is managed with [FVM](https://fvm.app/) and pinned in `.fvmrc` (**3.50.3**). FVM is the
standard way to develop this client; do not rely on a globally installed Flutter.

```sh
fvm install              # install the SDK pinned in .fvmrc (once per machine)
fvm flutter pub get
fvm flutter analyze
fvm flutter test
fvm flutter run -d linux # run the client on Linux
```

The install/build scripts prefer `fvm flutter` automatically when FVM is available and `.fvmrc`
exists; on a machine without FVM they fall back to `flutter` on `PATH`, `FLUTTER_HOME`, or
`~/development/flutter`. `TLOM_FLUTTER=/path/to/flutter` forces a specific binary.

## Install and artifacts

```sh
./install.sh                  # build current platform; on Linux install in /usr/local
./install.sh --local          # per-user in ~/.local, no sudo
./install.sh --prefix=DIR     # custom prefix
./install.sh --bundle         # build artifacts under dist/ without installing
./install.sh --all-platforms  # build every platform supported by the current host
./install.sh -U               # uninstall (same --local/--prefix as the install)
```

By default only the **current platform** is built: Linux on Linux, Windows on Windows, macOS on
macOS. Flutter desktop targets cannot be cross-compiled; `--all-platforms` builds every target the
host can build:

| Host    | `--all-platforms` targets | Artifacts |
|---------|---------------------------|-----------|
| Linux   | linux, android            | `dist/tlom-client-<ver>-linux-<arch>/` + `.tar.gz`, `dist/tlom-client-<ver>-android.apk` |
| Windows | windows, android          | `dist/tlom-client-<ver>-windows-x64.zip`, `dist/tlom-client-<ver>-android.apk` |
| macOS   | macos, ios, android       | macOS `.zip`, iOS `.ipa`, Android `.apk` |

Installation of the desktop client is supported on Linux: `<prefix>/bin/tlom-client`,
`<prefix>/lib/tlom-client/`, desktop entry `tlom-client.desktop` and icon `tlom-client.png` under
`<prefix>/share/`. On other hosts the installer only builds artifacts. A Linux bundle produced by
`--bundle` contains `install.sh`, so it installs without Flutter.

Other options: `--no-build` reuses existing build outputs; `--dry-run` prints the plan.
Server defaults are passed as `--dart-define`: desktop builds default to the local TLOM server
(`http://127.0.0.1:18080/api/v1`, `http://127.0.0.1:8180/realms/tlom`); override
`TLOM_API_URL`, `TLOM_OIDC_AUTHORITY`, `TLOM_OIDC_CLIENT_ID`, `TLOM_DEV_TOOLS` from the
environment to build for a different/published server (mobile builds bake the URL defines only
when explicitly set). The workspace-root `install.sh` runs the server installer and this one in
sequence and derives the client defaults from `--http-port` / `--oidc-port`.

## Build

```sh
tool/build.sh                 # Linux bundle (tar.gz) + Android APK → dist/
tool/build.sh linux           # one target only
```

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_windows.ps1   # on Windows → dist\*.zip
```

`tool/ci/github-windows.yml` is a ready-to-copy GitHub Actions workflow for the Windows build (never run yet).
`tool/build.sh` and `tool/build_windows.ps1` use `fvm flutter` when FVM is installed and `.fvmrc` is present.

Apple (on a Mac): `fvm flutter build macos --release`, `fvm flutter build ipa --release` (set your signing team in Xcode first).
On macOS, if saving the session fails, add the `keychain-access-groups` entitlement in `macos/Runner/*.entitlements`
(needs a signing identity); without it the app still works but asks to sign in at every start.

The Android release is signed with the **debug key** (fine for sideloading, not for a store): configure a real
`signingConfig` in `android/app/build.gradle.kts` before publishing.

## Server configuration

Precedence: value saved from the login screen ("Server settings") → environment variable (desktop only) →
`--dart-define` at build time → built-in default.

The installer bakes the local server defaults `http://127.0.0.1:18080/api/v1` and
`http://127.0.0.1:8180/realms/tlom` into desktop builds; pass `TLOM_API_URL` /
`TLOM_OIDC_AUTHORITY` to `./install.sh` for published/remote builds. The table below lists the
app's built-in defaults, used by `fvm flutter run` and mobile builds unless overridden.

| Name | Built-in default |
|------|------------------|
| `TLOM_API_URL` | `http://localhost:8080/api/v1` (Android: `http://10.0.2.2:8080/api/v1`) |
| `TLOM_OIDC_AUTHORITY` | `http://localhost:8180/realms/tlom` (Android: host `10.0.2.2`) |
| `TLOM_OIDC_CLIENT_ID` | `tlom-flutter` |
| `TLOM_DEV_TOOLS` (dart-define only) | `false`; `true` shows the database reset |
| `TLOM_OIDC_LOOPBACK_PORT` (dart-define only) | `18081`; must match the redirect URI registered in Keycloak |

A client installed by `./install.sh` (or its Linux bundle) already points to a local server started
with `tlomctl start`. Running an uninstalled build output directly still needs the addresses:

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

All Flutter commands go through FVM (see "Development setup (FVM)"):

```sh
fvm flutter analyze                            # static analysis
fvm flutter test                               # unit + widget tests (fake backend from test/fixtures/server.json)
TLOM_SHOTS=/tmp/shots fvm flutter test --update-goldens test/app_test.dart   # also writes a PNG of every screen
TLOM_E2E=1 fvm flutter test test/e2e           # against a real stack; see the header of live_server_test.dart
```

Translations and the manual are the canonical JSON assets `assets/i18n/{en,it}.json` and `assets/manual.json`:
edit them directly here (key/placeholder parity between locales is enforced by `test/i18n_test.dart`).
Keys that exist only in the native app live in `nativeMessages` (`lib/i18n/messages.dart`).
