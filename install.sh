#!/usr/bin/env bash
# TLOM Player Client installer — independent from the server.
#
#   ./install.sh               build the current platform + install the Linux client
#   ./install.sh --local       per-user install into ~/.local (never uses sudo)
#   ./install.sh --prefix=DIR  install under DIR
#   ./install.sh --bundle      build artifacts for the selected platforms, do not install
#   ./install.sh --all-platforms
#                              build every platform supported by the current host
#                              (Linux: linux + android; Windows: windows + android;
#                               macOS: macos + ios + android)
#   ./install.sh -U            uninstall what this installer recorded (preferences are kept)
#
# By default only the current platform is built (Flutter desktop builds cannot be
# cross-compiled: linux only on Linux, windows only on Windows, macos/ios only on macOS).
#
# Server defaults baked in at build time (passed to flutter as --dart-define):
#   TLOM_API_URL           desktop installer default: http://127.0.0.1:18080/api/v1
#   TLOM_OIDC_AUTHORITY    desktop installer default: http://127.0.0.1:8180/realms/tlom
#   TLOM_OIDC_CLIENT_ID    default: tlom-flutter
#   TLOM_DEV_TOOLS         optional: 1
# Desktop builds default to the local TLOM server; override these variables for
# published/remote builds. Mobile builds bake them only when explicitly set.
# At runtime the client also reads the same variables from the environment; a server
# saved from the login screen takes precedence over env, dart-defines and defaults.
#
# The server (TLOM-server) is installed separately with TLOM-server/install.sh.
set -euo pipefail

ROOT=$(cd "$(dirname -- "$(readlink -f -- "$0")")" && pwd)
ARCH=$(uname -m)
case $ARCH in
	x86_64)
		ARTIFACT_ARCH=x64
		FLUTTER_LINUX_ARCH=x64
		;;
	aarch64 | arm64)
		ARTIFACT_ARCH=arm64
		FLUTTER_LINUX_ARCH=arm64
		;;
	*)
		ARTIFACT_ARCH=$ARCH
		FLUTTER_LINUX_ARCH=$ARCH
		;;
esac

HOST_OS=
case $(uname -s) in
	Linux*) HOST_OS=linux ;;
	Darwin*) HOST_OS=macos ;;
	MINGW* | MSYS* | CYGWIN*) HOST_OS=windows ;;
	*) HOST_OS=$(uname -s | tr '[:upper:]' '[:lower:]') ;;
esac

BUNDLE_SOURCE=0
if [ -x "$ROOT/tlom_client" ] && [ -d "$ROOT/lib" ] && [ -d "$ROOT/data" ] && [ ! -f "$ROOT/pubspec.yaml" ]; then
	BUNDLE_SOURCE=1
fi

VERSION=
if [ -f "$ROOT/pubspec.yaml" ]; then
	VERSION=$(sed -n 's/^version: *\([^+]*\).*/\1/p' "$ROOT/pubspec.yaml" | head -1)
fi
if [ -z "$VERSION" ] && [ -f "$ROOT/version" ]; then
	VERSION=$(cat "$ROOT/version")
fi
VERSION=${TLOM_VERSION:-${VERSION:-0.1.0}}

if [ -f "$ROOT/packaging/tlom-client.desktop" ]; then
	DESKTOP_SRC=$ROOT/packaging/tlom-client.desktop
	ICON_SRC=$ROOT/packaging/tlom-client.png
else
	DESKTOP_SRC=$ROOT/tlom-client.desktop
	ICON_SRC=$ROOT/tlom-client.png
fi

LOCAL=0
PREFIX=
UNINSTALL=0
BUNDLE=0
NO_BUILD=0
DRY_RUN=0
ALL_PLATFORMS=0

say() {
	printf '%s\n' "$*"
}
step() {
	printf '\n==> %s\n' "$*"
}
warn() {
	printf 'tlom-client: %s\n' "$*" >&2
}
die() {
	printf 'tlom-client: %s\n' "$*" >&2
	exit 1
}

usage() {
	cat <<'EOF'
TLOM Player Client installer — builds platform executables and installs the Linux client

Usage: ./install.sh [options]

  (none)                 build the current platform and install it on Linux
                         (/usr/local, sudo only to copy files)
  --local                install for the current user (~/.local), never uses sudo
  --prefix=DIR           install under DIR (default /usr/local)
  --bundle               do not install: only build artifacts under dist/
  --all-platforms        build all platforms supported by the current host
                         (Linux: linux + android; Windows: windows + android;
                          macOS: macos + ios + android)
  -U, --uninstall        remove the files this installer recorded (preferences are kept)
  --no-build             reuse the existing build outputs instead of rebuilding
  --dry-run              print what would happen and exit
  -h, --help             this help

Default platform selection: only the current platform is built (linux on Linux,
windows on Windows, macos on macOS). Flutter desktop targets are not cross-compiled;
--all-platforms builds every target the current host can build.

Build requirements (source checkout only): FVM with the project SDK (.fvmrc), or
Flutter SDK on PATH, FLUTTER_HOME or ~/development/flutter, plus the matching
platform toolchain. TLOM_FLUTTER=/path/to/flutter overrides the detection.
Android additionally needs the Android SDK; Windows needs Visual Studio C++;
macOS/iOS need Xcode.
Runtime requirements (Linux): GTK 3 and a graphical session; libsecret + a keyring
are optional. No Java, PostgreSQL or Keycloak is needed on the client machine.

Server defaults baked into the build:
  Desktop builds default to the local TLOM server (http://127.0.0.1:18080/api/v1,
  http://127.0.0.1:8180/realms/tlom). Override for published/remote builds:
  TLOM_API_URL=... TLOM_OIDC_AUTHORITY=... TLOM_OIDC_CLIENT_ID=... ./install.sh

After installing on Linux:
  tlom-client            start the Player Client
  Uninstall:             re-run this script with -U (and the same --local/--prefix)

Linux files: <prefix>/bin/tlom-client, <prefix>/lib/tlom-client,
             <prefix>/share/applications/tlom-client.desktop,
             <prefix>/share/icons/hicolor/192x192/apps/tlom-client.png
EOF
}

for arg in "$@"; do
	case $arg in
		--local) LOCAL=1 ;;
		--prefix=*) PREFIX=${arg#*=} ;;
		-U | --uninstall) UNINSTALL=1 ;;
		--bundle) BUNDLE=1 ;;
		--all-platforms) ALL_PLATFORMS=1 ;;
		--no-build) NO_BUILD=1 ;;
		--dry-run) DRY_RUN=1 ;;
		-h | --help)
			usage
			exit 0
			;;
		*) die "unknown option '$arg' (try --help)" ;;
	esac
done

if [ -n "$PREFIX" ] && [ "$LOCAL" = 1 ]; then
	die "--local and --prefix are mutually exclusive"
fi
if [ "$LOCAL" = 1 ] && [ -z "$PREFIX" ]; then
	PREFIX=$HOME/.local
fi
PREFIX=${PREFIX:-/usr/local}
PREFIX=$(cd "$PREFIX" 2>/dev/null && pwd || printf '%s' "$PREFIX")

BIN_DIR=$PREFIX/bin
APP_DIR=$PREFIX/lib/tlom-client
DESKTOP_DIR=$PREFIX/share/applications
ICON_DIR=$PREFIX/share/icons/hicolor/192x192/apps

NEED_SUDO=0
if [ "$BUNDLE" = 0 ] && [ "$(id -u)" -ne 0 ]; then
	probe=$PREFIX
	while [ ! -e "$probe" ] && [ "$probe" != / ] && [ "$probe" != . ]; do
		probe=$(dirname -- "$probe")
	done
	[ -w "$probe" ] || NEED_SUDO=1
fi
as_root() {
	if [ "$NEED_SUDO" = 1 ]; then
		sudo "$@"
	else
		"$@"
	fi
}

DESKTOP_API_URL=http://127.0.0.1:18080/api/v1
DESKTOP_OIDC_AUTHORITY=http://127.0.0.1:8180/realms/tlom

DART_DEFINES=()
for name in TLOM_API_URL TLOM_OIDC_AUTHORITY TLOM_OIDC_CLIENT_ID TLOM_DEV_TOOLS; do
	[ -n "${!name:-}" ] && DART_DEFINES+=("--dart-define=$name=${!name}")
done

TARGET_DEFINES=()
set_target_defines() {
	local target=$1 api=${TLOM_API_URL:-} oidc=${TLOM_OIDC_AUTHORITY:-}
	case $target in
		linux | windows | macos)
			: "${api:=$DESKTOP_API_URL}"
			: "${oidc:=$DESKTOP_OIDC_AUTHORITY}"
			;;
	esac
	TARGET_DEFINES=()
	[ -n "$api" ] && TARGET_DEFINES+=("--dart-define=TLOM_API_URL=$api")
	[ -n "$oidc" ] \
		&& TARGET_DEFINES+=("--dart-define=TLOM_OIDC_AUTHORITY=$oidc")
	[ -n "${TLOM_OIDC_CLIENT_ID:-}" ] \
		&& TARGET_DEFINES+=("--dart-define=TLOM_OIDC_CLIENT_ID=${TLOM_OIDC_CLIENT_ID}")
	[ -n "${TLOM_DEV_TOOLS:-}" ] \
		&& TARGET_DEFINES+=("--dart-define=TLOM_DEV_TOOLS=${TLOM_DEV_TOOLS}")
	return 0
}

host_targets() {
	case $HOST_OS in
		linux) printf '%s\n' linux android ;;
		windows) printf '%s\n' windows android ;;
		macos) printf '%s\n' macos ios android ;;
		*) printf '%s\n' "$HOST_OS" ;;
	esac
}

SELECTED_TARGETS=()
if [ "$BUNDLE_SOURCE" = 1 ]; then
	if [ "$BUNDLE" = 1 ]; then
		die "--bundle is only available from the Flutter source tree"
	fi
	if [ "$ALL_PLATFORMS" = 1 ]; then
		die "--all-platforms is only available from the Flutter source tree"
	fi
	SELECTED_TARGETS=(linux)
elif [ "$ALL_PLATFORMS" = 1 ]; then
	while IFS= read -r target; do
		SELECTED_TARGETS+=("$target")
	done < <(host_targets)
else
	SELECTED_TARGETS=("$HOST_OS")
fi

target_selected() {
	local target
	for target in "${SELECTED_TARGETS[@]}"; do
		[ "$target" = "$1" ] && return 0
	done
	return 1
}

FLUTTER_BIN=
FLUTTER_VIA_FVM=0
find_flutter() {
	if [ -z "${TLOM_FLUTTER:-}" ] && [ -f "$ROOT/.fvmrc" ] && command -v fvm >/dev/null 2>&1; then
		FLUTTER_BIN=$(command -v fvm)
		FLUTTER_VIA_FVM=1
		return 0
	fi
	local candidate
	for candidate in "${TLOM_FLUTTER:-}" "$(command -v flutter || true)" \
		"${FLUTTER_HOME:+$FLUTTER_HOME/bin/flutter}" "$HOME/development/flutter/bin/flutter"; do
		if [ -n "$candidate" ] && [ -x "$candidate" ]; then
			FLUTTER_BIN=$candidate
			export PATH="$(dirname -- "$FLUTTER_BIN"):$PATH"
			return 0
		fi
	done
	die "Flutter SDK not found: install FVM and run 'fvm install' in $ROOT (.fvmrc), \
install Flutter (https://docs.flutter.dev/get-started/install), or set TLOM_FLUTTER=/path/to/flutter"
}

run_flutter() {
	local flutter_cmd=("$FLUTTER_BIN" --suppress-analytics)
	if [ "$FLUTTER_VIA_FVM" = 1 ]; then
		flutter_cmd=("$FLUTTER_BIN" flutter --suppress-analytics)
	fi
	(
		cd "$ROOT"
		"${flutter_cmd[@]}" "$@"
	)
}

APP_SOURCE=
LINUX_APP_SOURCE=
ARTIFACTS=()

package_linux() {
	local bundle=$ROOT/build/linux/$FLUTTER_LINUX_ARCH/release/bundle
	local name=tlom-client-$VERSION-linux-$ARTIFACT_ARCH
	local out=$ROOT/dist/$name
	step "Packaging the Linux client (dist/$name)"
	[ -f "$DESKTOP_SRC" ] || die "missing desktop entry template $DESKTOP_SRC"
	[ -f "$ICON_SRC" ] || die "missing icon $ICON_SRC"
	rm -rf "$out"
	mkdir -p "$out"
	cp -a "$bundle/tlom_client" "$bundle/lib" "$bundle/data" "$out/"
	chmod 0755 "$out/tlom_client"
	install -m 0644 "$DESKTOP_SRC" "$out/tlom-client.desktop"
	install -m 0644 "$ICON_SRC" "$out/tlom-client.png"
	install -m 0755 "$ROOT/install.sh" "$out/install.sh"
	printf '%s\n' "$VERSION" >"$out/version"
	cat >"$out/README.txt" <<EOF
TLOM Client $VERSION — Linux $ARTIFACT_ARCH package (Player Client only, no server)

Install:
  ./install.sh --local          install for the current user (~/.local, no sudo)
  sudo ./install.sh             install system-wide (/usr/local)
  ./install.sh --prefix=DIR     install under a custom prefix
  ./install.sh --local -U       uninstall (use the same --local/--prefix as the install)

Run without installing:
  ./tlom_client

The server is a separate application (TLOM-server). This desktop build is
preconfigured for the local default server (http://127.0.0.1:18080/api/v1 and
http://127.0.0.1:8180/realms/tlom). Configure another server from the login
screen ("Server settings") or with environment variables:
  TLOM_API_URL=http://127.0.0.1:18080/api/v1 \\
  TLOM_OIDC_AUTHORITY=http://127.0.0.1:8180/realms/tlom ./tlom_client
Requirements: GTK 3 and a graphical session; libsecret + a keyring keep you signed in
between runs (optional). No Java, PostgreSQL or Keycloak is needed on the client machine.
EOF
	tar -C "$ROOT/dist" -czf "$ROOT/dist/$name.tar.gz" "$name"
	LINUX_APP_SOURCE=$bundle
	ARTIFACTS+=("$ROOT/dist/$name.tar.gz")
	say "Artifact:    $ROOT/dist/$name.tar.gz"
}

build_linux() {
	local bundle=$ROOT/build/linux/$FLUTTER_LINUX_ARCH/release/bundle
	if [ "$NO_BUILD" = 1 ]; then
		[ -x "$bundle/tlom_client" ] || die "--no-build requires a previous Linux build in $bundle"
	else
		step "Building the Player Client (Linux release bundle)"
		set_target_defines linux
		run_flutter build linux --release "${TARGET_DEFINES[@]}" \
			|| die "Player Client Linux build failed (run '$FLUTTER_BIN doctor' to check the Linux toolchain)"
		[ -x "$bundle/tlom_client" ] || die "Player Client build produced no $bundle/tlom_client"
	fi
	package_linux
}

build_android() {
	local apk=$ROOT/build/app/outputs/flutter-apk/app-release.apk
	local out=$ROOT/dist/tlom-client-$VERSION-android.apk
	if [ "$NO_BUILD" = 1 ]; then
		[ -f "$apk" ] || die "--no-build requires a previous Android build at $apk"
	else
		step "Building the Player Client (Android release APK)"
		set_target_defines android
		run_flutter build apk --release "${TARGET_DEFINES[@]}" \
			|| die "Player Client Android build failed (check the Android SDK and JDK configuration)"
		[ -f "$apk" ] || die "Player Client build produced no $apk"
	fi
	mkdir -p "$ROOT/dist"
	cp -f -- "$apk" "$out"
	ARTIFACTS+=("$out")
	say "Artifact:    $out"
}

build_windows() {
	[ "$HOST_OS" = windows ] || die "Windows desktop builds require a Windows host (Flutter does not cross-compile desktop targets)"
	local zip=$ROOT/dist/tlom-client-$VERSION-windows-x64.zip
	if [ "$NO_BUILD" = 0 ]; then
		step "Building the Player Client (Windows release)"
		set_target_defines windows
		local ps=
		for candidate in powershell.exe pwsh.exe pwsh; do
			if command -v "$candidate" >/dev/null 2>&1; then
				ps=$candidate
				break
			fi
		done
		if [ -n "$ps" ]; then
			(cd "$ROOT" && "$ps" -NoProfile -ExecutionPolicy Bypass -File tool/build_windows.ps1) \
				|| die "Player Client Windows build failed"
		else
			run_flutter build windows --release "${TARGET_DEFINES[@]}" \
				|| die "Player Client Windows build failed (Visual Studio C++ + ATL required)"
			mkdir -p "$ROOT/dist"
			(
				cd "$ROOT/build/windows/x64/runner/Release"
				zip -qr "$zip" .
			) || die "could not create $zip"
		fi
	fi
	[ -f "$zip" ] || die "--no-build requires a previous Windows artifact at $zip"
	ARTIFACTS+=("$zip")
	say "Artifact:    $zip"
}

build_macos() {
	[ "$HOST_OS" = macos ] || die "macOS builds require a macOS host (Flutter does not cross-compile desktop targets)"
	local app=$ROOT/build/macos/Build/Products/Release/tlom_client.app
	local zip=$ROOT/dist/tlom-client-$VERSION-macos-$ARCH.zip
	if [ "$NO_BUILD" = 0 ]; then
		step "Building the Player Client (macOS release)"
		set_target_defines macos
		run_flutter build macos --release "${TARGET_DEFINES[@]}" \
			|| die "Player Client macOS build failed (Xcode required)"
		[ -d "$app" ] || die "Player Client build produced no $app"
		mkdir -p "$ROOT/dist"
		(
			cd "$(dirname -- "$app")"
			ditto -c -k --keepParent "$(basename -- "$app")" "$zip"
		) || die "could not create $zip"
	fi
	[ -f "$zip" ] || die "--no-build requires a previous macOS artifact at $zip"
	ARTIFACTS+=("$zip")
	say "Artifact:    $zip"
}

build_ios() {
	[ "$HOST_OS" = macos ] || die "iOS builds require a macOS host (Xcode required)"
	if [ "$NO_BUILD" = 0 ]; then
		step "Building the Player Client (iOS release IPA)"
		set_target_defines ios
		run_flutter build ipa --release "${TARGET_DEFINES[@]}" \
			|| die "Player Client iOS build failed (Xcode/signing required)"
	fi
	local ipa
	ipa=$(find "$ROOT/build/ios/ipa" -maxdepth 1 -name '*.ipa' -type f 2>/dev/null | head -1 || true)
	[ -n "$ipa" ] || die "--no-build requires a previous iOS build in $ROOT/build/ios/ipa"
	mkdir -p "$ROOT/dist"
	local out=$ROOT/dist/tlom-client-$VERSION-ios.ipa
	cp -f -- "$ipa" "$out"
	ARTIFACTS+=("$out")
	say "Artifact:    $out"
}

build_target() {
	case $1 in
		linux) build_linux ;;
		android) build_android ;;
		windows) build_windows ;;
		macos) build_macos ;;
		ios) build_ios ;;
		*) die "unsupported platform '$1' (supported on $HOST_OS: $(host_targets | paste -sd, -))" ;;
	esac
}

install_app() {
	step "Installing into $PREFIX"
	[ -f "$DESKTOP_SRC" ] || die "missing desktop entry template $DESKTOP_SRC"
	[ -f "$ICON_SRC" ] || die "missing icon $ICON_SRC"
	[ -x "$APP_SOURCE/tlom_client" ] || die "missing executable $APP_SOURCE/tlom_client"

	local staging
	staging=$(mktemp -d)
	trap "rm -rf -- '$staging'" EXIT
	cp -a "$APP_SOURCE/tlom_client" "$APP_SOURCE/lib" "$APP_SOURCE/data" "$staging/"
	printf '%s\n' "$VERSION" >"$staging/version"
	cat >"$staging/tlom-client" <<EOF
#!/usr/bin/env bash
exec "$APP_DIR/tlom_client" "\$@"
EOF
	chmod 0755 "$staging/tlom-client"
	sed "s#@BIN_DIR@#$BIN_DIR#g" "$DESKTOP_SRC" >"$staging/tlom-client.desktop"

	local app_files
	app_files=$(mktemp)
	(
		cd "$staging"
		find tlom_client lib data version \( -type f -o -type l \) | sort
	) >"$app_files"
	{
		sed "s#^#$APP_DIR/#" "$app_files"
		printf '%s\n' "$APP_DIR/installed-files.txt" "$BIN_DIR/tlom-client" \
			"$DESKTOP_DIR/tlom-client.desktop" "$ICON_DIR/tlom-client.png"
	} >"$staging/installed-files.txt"
	rm -f -- "$app_files"

	as_root mkdir -p "$(dirname -- "$APP_DIR")" "$BIN_DIR" "$DESKTOP_DIR" "$ICON_DIR"

	local holding
	holding=$(as_root mktemp -d "$APP_DIR.install.XXXXXX")
	if ! as_root mkdir "$holding/new" \
		|| ! as_root cp -a "$staging/tlom_client" "$staging/lib" "$staging/data" "$staging/version" "$holding/new/" \
		|| ! as_root install -m 0644 "$staging/installed-files.txt" "$holding/new/installed-files.txt"; then
		as_root rm -rf -- "$holding"
		die "could not stage installation under $PREFIX"
	fi

	if [ -e "$APP_DIR" ] || [ -L "$APP_DIR" ]; then
		if ! as_root mv -T -- "$APP_DIR" "$holding/previous"; then
			as_root rm -rf -- "$holding"
			die "could not move the previous installation"
		fi
	fi
	if ! as_root mv -T -- "$holding/new" "$APP_DIR"; then
		if [ -e "$holding/previous" ] || [ -L "$holding/previous" ]; then
			as_root mv -T -- "$holding/previous" "$APP_DIR" || die "previous installation saved at $holding/previous"
		fi
		as_root rm -rf -- "$holding"
		die "could not activate the staged installation"
	fi

	as_root install -m 0755 "$staging/tlom-client" "$BIN_DIR/tlom-client"
	as_root install -m 0644 "$staging/tlom-client.desktop" "$DESKTOP_DIR/tlom-client.desktop"
	as_root install -m 0644 "$ICON_SRC" "$ICON_DIR/tlom-client.png"
	as_root rm -rf -- "$holding"
	rm -rf -- "$staging"
	trap - EXIT
}

uninstall() {
	local list=$APP_DIR/installed-files.txt
	[ -f "$list" ] || die "no installation recorded in $APP_DIR (nothing to uninstall)"
	step "Removing the files recorded in $list"
	while IFS= read -r file; do
		[ -n "$file" ] || continue
		# never remove anything outside the recorded install tree
		case $file in
			"$APP_DIR"/* | "$BIN_DIR"/tlom-client | "$DESKTOP_DIR"/tlom-client.desktop | "$ICON_DIR"/tlom-client.png)
				as_root rm -f "$file"
				;;
			*) warn "skipping unexpected path $file" ;;
		esac
	done <"$list"
	as_root rm -rf "$APP_DIR"
	say ""
	say "Removed the TLOM Player Client installation from $PREFIX."
	say "Preferences saved by the app (including server settings) are kept."
}

planned_summary() {
	say "TLOM client installer plan"
	say "  host          $HOST_OS ($ARCH)"
	say "  platforms     ${SELECTED_TARGETS[*]}$([ "$ALL_PLATFORMS" = 1 ] && echo " (--all-platforms)" || echo " (current platform)")"
	if [ "$UNINSTALL" = 1 ]; then
		say "  action        uninstall"
		return 0
	fi
	say "  source        $([ "$BUNDLE_SOURCE" = 1 ] && echo "prebuilt bundle $ROOT" || echo "TLOM-flutter source")"
	say "  version       $VERSION"
	if [ "$BUNDLE" = 1 ]; then
		say "  target        artifacts only in $ROOT/dist (--bundle)"
	elif [ "$BUNDLE_SOURCE" = 1 ] || { target_selected linux && [ "$HOST_OS" = linux ]; }; then
		say "  target        install Linux client under $PREFIX$([ "$NEED_SUDO" = 1 ] && echo ' (sudo for the copy step)')"
		say "  binary        $BIN_DIR/tlom-client"
		say "  app files     $APP_DIR"
	else
		say "  target        artifacts only in $ROOT/dist (Linux installation runs on Linux hosts)"
	fi
	if [ "${#DART_DEFINES[@]}" -gt 0 ]; then
		say "  dart-defines  ${DART_DEFINES[*]}"
	else
		say "  dart-defines  desktop $DESKTOP_API_URL / $DESKTOP_OIDC_AUTHORITY (env-overridable)"
	fi
	if [ "$NO_BUILD" = 1 ]; then
		say "  build         reused"
	fi
}

main() {
	planned_summary
	[ "$DRY_RUN" = 1 ] && {
		say ""
		say "dry run: nothing else was done"
		exit 0
	}
	[ "$UNINSTALL" = 1 ] && {
		uninstall
		exit 0
	}

	if [ "$BUNDLE_SOURCE" = 1 ]; then
		APP_SOURCE=$ROOT
	else
		if [ "$NO_BUILD" = 0 ] && [ "${#SELECTED_TARGETS[@]}" -gt 0 ]; then
			find_flutter
			step "Fetching Flutter dependencies"
			run_flutter pub get || die "flutter pub get failed"
		fi
		local target
		for target in "${SELECTED_TARGETS[@]}"; do
			build_target "$target"
		done
	fi

	if [ "$BUNDLE" = 1 ]; then
		say ""
		say "Artifacts built (not installed because of --bundle)."
		local artifact
		for artifact in "${ARTIFACTS[@]}"; do
			say "  $artifact"
		done
		exit 0
	fi

	if [ "$BUNDLE_SOURCE" = 0 ]; then
		if target_selected linux && [ "$HOST_OS" = linux ]; then
			APP_SOURCE=$LINUX_APP_SOURCE
		else
			say ""
			say "Built artifacts (Linux client installation is only supported on Linux hosts):"
			local artifact
			for artifact in "${ARTIFACTS[@]}"; do
				say "  $artifact"
			done
			exit 0
		fi
	fi

	install_app

	step "Done"
	say "Start the Player Client: $BIN_DIR/tlom-client"
	say "Desktop entry:          $DESKTOP_DIR/tlom-client.desktop"
	say "Server:                 preconfigured for $DESKTOP_API_URL / $DESKTOP_OIDC_AUTHORITY"
	say "                        override in the login screen or with TLOM_API_URL / TLOM_OIDC_AUTHORITY"
	if [ "${#ARTIFACTS[@]}" -gt 0 ]; then
		say "Artifacts:              $ROOT/dist"
	fi
	case ":$PATH:" in
		*":$BIN_DIR:"*) ;;
		*) warn "$BIN_DIR is not in PATH: use the full path or add it to your shell profile" ;;
	esac
}

main "$@"
