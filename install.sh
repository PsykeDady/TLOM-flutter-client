#!/usr/bin/env bash
# TLOM Player Client installer — independent from the server.
#
#   ./install.sh               system-wide install into /usr/local (sudo only to copy files)
#   ./install.sh --local       per-user install into ~/.local (never uses sudo)
#   ./install.sh --prefix=DIR  install under DIR
#   ./install.sh --bundle      build a relocatable client package under dist/
#   ./install.sh -U            uninstall what this installer recorded (preferences are kept)
#
# Optional server defaults baked in at build time (passed to flutter as --dart-define):
#   TLOM_API_URL           e.g. http://127.0.0.1:18080/api/v1
#   TLOM_OIDC_AUTHORITY    e.g. http://127.0.0.1:8180/realms/tlom
#   TLOM_OIDC_CLIENT_ID    default: tlom-flutter
#   TLOM_DEV_TOOLS         optional: 1
# At runtime the client also reads the same variables from the environment; a server
# saved from the login screen takes precedence over env, dart-defines and defaults.
#
# The server (TLOM-server) is installed separately by the workspace installer.
set -euo pipefail

ROOT=$(cd "$(dirname -- "$(readlink -f -- "$0")")" && pwd)
ARCH=$(uname -m)
case $ARCH in
	x86_64) ARTIFACT_ARCH=x64; FLUTTER_LINUX_ARCH=x64 ;;
	aarch64|arm64) ARTIFACT_ARCH=arm64; FLUTTER_LINUX_ARCH=arm64 ;;
	*) ARTIFACT_ARCH=$ARCH; FLUTTER_LINUX_ARCH=$ARCH ;;
esac

BUNDLE_SOURCE=0
if [ -x "$ROOT/tlom_client" ] && [ -d "$ROOT/lib" ] && [ -d "$ROOT/data" ] && [ ! -f "$ROOT/pubspec.yaml" ]; then
	BUNDLE_SOURCE=1
fi

VERSION=
if [ -f "$ROOT/pubspec.yaml" ]; then
	VERSION=$(sed -n 's/^version: *\([^+]*\).*/\1/p' "$ROOT/pubspec.yaml" | head -1)
fi
if [ -z "$VERSION" ] && [ -f "$ROOT/version" ]; then VERSION=$(cat "$ROOT/version"); fi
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

say() { printf '%s\n' "$*"; }
step() { printf '\n==> %s\n' "$*"; }
warn() { printf 'tlom-client: %s\n' "$*" >&2; }
die() { printf 'tlom-client: %s\n' "$*" >&2; exit 1; }

usage() {
	cat <<'EOF'
TLOM Player Client installer — Linux desktop client (no server dependencies)

Usage: ./install.sh [options]

  (none)                 install system-wide into /usr/local (sudo only to copy files)
  --local                install for the current user (~/.local), never uses sudo
  --prefix=DIR           install under DIR (default /usr/local)
  --bundle               do not install: build dist/tlom-client-<version>-linux-<arch>/ plus a .tar.gz
  -U, --uninstall        remove the files this installer recorded (preferences are kept)
  --no-build             reuse the previous build in build/linux/<arch>/release/bundle
  --dry-run              print what would happen and exit
  -h, --help             this help

Build requirements (source checkout only): Flutter SDK on PATH, FLUTTER_HOME or
~/development/flutter, with its Linux desktop toolchain (clang, cmake, ninja,
pkg-config, GTK 3 headers). A package built with --bundle installs with --no-build.
Runtime requirements: GTK 3 and a graphical session; libsecret + a keyring are optional.
No Java, PostgreSQL or Keycloak is needed on the client machine.

Server defaults baked into the build (optional):
  TLOM_API_URL=... TLOM_OIDC_AUTHORITY=... TLOM_OIDC_CLIENT_ID=... ./install.sh

After installing:
  tlom-client            start the Player Client
  Uninstall:             re-run this script with -U (and the same --local/--prefix)

Files:      <prefix>/bin/tlom-client, <prefix>/lib/tlom-client,
            <prefix>/share/applications/tlom-client.desktop,
            <prefix>/share/icons/hicolor/192x192/apps/tlom-client.png
EOF
}

for arg in "$@"; do
	case $arg in
		--local) LOCAL=1 ;;
		--prefix=*) PREFIX=${arg#*=} ;;
		-U|--uninstall) UNINSTALL=1 ;;
		--bundle) BUNDLE=1 ;;
		--no-build) NO_BUILD=1 ;;
		--dry-run) DRY_RUN=1 ;;
		-h|--help) usage; exit 0 ;;
		*) die "unknown option '$arg' (try --help)" ;;
	esac
done

if [ -n "$PREFIX" ] && [ "$LOCAL" = 1 ]; then die "--local and --prefix are mutually exclusive"; fi
if [ "$LOCAL" = 1 ] && [ -z "$PREFIX" ]; then PREFIX=$HOME/.local; fi
PREFIX=${PREFIX:-/usr/local}
PREFIX=$(cd "$PREFIX" 2>/dev/null && pwd || printf '%s' "$PREFIX")

BIN_DIR=$PREFIX/bin
APP_DIR=$PREFIX/lib/tlom-client
DESKTOP_DIR=$PREFIX/share/applications
ICON_DIR=$PREFIX/share/icons/hicolor/192x192/apps

NEED_SUDO=0
if [ "$BUNDLE" = 0 ] && [ "$(id -u)" -ne 0 ]; then
	probe=$PREFIX
	while [ ! -e "$probe" ] && [ "$probe" != / ] && [ "$probe" != . ]; do probe=$(dirname -- "$probe"); done
	[ -w "$probe" ] || NEED_SUDO=1
fi
as_root() {
	if [ "$NEED_SUDO" = 1 ]; then sudo "$@"; else "$@"; fi
}

DART_DEFINES=()
for name in TLOM_API_URL TLOM_OIDC_AUTHORITY TLOM_OIDC_CLIENT_ID TLOM_DEV_TOOLS; do
	[ -n "${!name:-}" ] && DART_DEFINES+=("--dart-define=$name=${!name}")
done

FLUTTER_BIN=
find_flutter() {
	local candidate
	for candidate in "${TLOM_FLUTTER:-}" "$(command -v flutter || true)" \
		"${FLUTTER_HOME:+$FLUTTER_HOME/bin/flutter}" "$HOME/development/flutter/bin/flutter"; do
		if [ -n "$candidate" ] && [ -x "$candidate" ]; then
			FLUTTER_BIN=$candidate
			return 0
		fi
	done
	die "Flutter SDK not found: install it (https://docs.flutter.dev/get-started/install/linux) or set TLOM_FLUTTER=/path/to/flutter"
}

APP_SOURCE=
resolve_source() {
	if [ "$BUNDLE_SOURCE" = 1 ]; then
		APP_SOURCE=$ROOT
		return 0
	fi
	local bundle=$ROOT/build/linux/$FLUTTER_LINUX_ARCH/release/bundle
	if [ "$NO_BUILD" = 1 ]; then
		[ -x "$bundle/tlom_client" ] || die "--no-build requires a previous build in $bundle"
		APP_SOURCE=$bundle
		return 0
	fi
	find_flutter
	step "Building the Player Client (TLOM-flutter/, Linux release bundle)"
	(
		cd "$ROOT"
		"$FLUTTER_BIN" --suppress-analytics pub get
		"$FLUTTER_BIN" --suppress-analytics build linux --release "${DART_DEFINES[@]}"
	) || die "Player Client build failed (run '$FLUTTER_BIN doctor' to check the Linux toolchain)"
	[ -x "$bundle/tlom_client" ] || die "Player Client build produced no $bundle/tlom_client"
	APP_SOURCE=$bundle
}

bundle_package() {
	local name=tlom-client-$VERSION-linux-$ARTIFACT_ARCH
	local out=$ROOT/dist/$name
	step "Creating the client package dist/$name"
	[ -f "$DESKTOP_SRC" ] || die "missing desktop entry template $DESKTOP_SRC"
	[ -f "$ICON_SRC" ] || die "missing icon $ICON_SRC"
	rm -rf "$out"
	mkdir -p "$out"
	cp -a "$APP_SOURCE/tlom_client" "$APP_SOURCE/lib" "$APP_SOURCE/data" "$out/"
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

The server is a separate application (TLOM-server). Configure its address from the
login screen ("Server settings") or with environment variables:
  TLOM_API_URL=http://127.0.0.1:18080/api/v1 \\
  TLOM_OIDC_AUTHORITY=http://127.0.0.1:8180/realms/tlom ./tlom_client
Requirements: GTK 3 and a graphical session; libsecret + a keyring keep you signed in
between runs (optional). No Java, PostgreSQL or Keycloak is needed on the client machine.
EOF
	tar -C "$ROOT/dist" -czf "$ROOT/dist/$name.tar.gz" "$name"
	say ""
	say "Bundle:      dist/$name/"
	say "Archive:     dist/$name.tar.gz"
	say "Install:     ./install.sh --local   (inside the extracted bundle)"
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
	if ! as_root mkdir "$holding/new" ||
		! as_root cp -a "$staging/tlom_client" "$staging/lib" "$staging/data" "$staging/version" "$holding/new/" ||
		! as_root install -m 0644 "$staging/installed-files.txt" "$holding/new/installed-files.txt"; then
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
			"$APP_DIR"/*|"$BIN_DIR"/tlom-client|"$DESKTOP_DIR"/tlom-client.desktop|"$ICON_DIR"/tlom-client.png)
				as_root rm -f "$file" ;;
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
	say "  target        $([ "$BUNDLE" = 1 ] && echo "bundle in $ROOT/dist" || echo "$PREFIX")"
	[ "$BUNDLE" = 0 ] && say "  prefix        $PREFIX$([ "$NEED_SUDO" = 1 ] && echo ' (sudo for the copy step)')"
	say "  version       $VERSION"
	say "  source        $([ "$BUNDLE_SOURCE" = 1 ] && echo "bundle $ROOT" || echo "TLOM-flutter source")"
	say "  binary        $BIN_DIR/tlom-client"
	say "  app files     $APP_DIR"
	if [ "${#DART_DEFINES[@]}" -gt 0 ]; then
		say "  dart-defines  ${DART_DEFINES[*]}"
	fi
	if [ "$NO_BUILD" = 1 ]; then say "  build         reused (build/linux/$FLUTTER_LINUX_ARCH/release/bundle)"; fi
	if [ "$UNINSTALL" = 1 ]; then say "  action        uninstall"; fi
}

main() {
	planned_summary
	[ "$DRY_RUN" = 1 ] && { say ""; say "dry run: nothing else was done"; exit 0; }
	[ "$UNINSTALL" = 1 ] && { uninstall; exit 0; }

	resolve_source
	if [ "$BUNDLE" = 1 ]; then
		bundle_package
		exit 0
	fi
	install_app

	step "Done"
	say "Start the Player Client: $BIN_DIR/tlom-client"
	say "Desktop entry:          $DESKTOP_DIR/tlom-client.desktop"
	say "Server:                 set it in the login screen or export TLOM_API_URL / TLOM_OIDC_AUTHORITY"
	case ":$PATH:" in
		*":$BIN_DIR:"*) ;;
		*) warn "$BIN_DIR is not in PATH: use the full path or add it to your shell profile" ;;
	esac
}

main "$@"
