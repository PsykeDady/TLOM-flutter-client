#!/usr/bin/env bash
# Builds release artifacts on a Linux host and collects them in dist/.
#   tool/build.sh [linux] [android]        (default: both)
# Desktop builds default to the local TLOM server (127.0.0.1:18080/8180) via install.sh.
# Server defaults can be overridden/baked in: TLOM_API_URL=… TLOM_OIDC_AUTHORITY=… TLOM_OIDC_CLIENT_ID=… tool/build.sh
# Windows/macOS/iOS need their own host OS: see README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

FLUTTER=()
if [ -z "${FLUTTER_HOME:-}" ] && [ -f .fvmrc ] && command -v fvm >/dev/null 2>&1; then
	FLUTTER=(fvm flutter)
else
	export PATH="${FLUTTER_HOME:-$HOME/development/flutter}/bin:$PATH"
	command -v flutter >/dev/null || {
		echo "flutter not found (install FVM and run 'fvm install', or set FLUTTER_HOME)" >&2
		exit 1
	}
	FLUTTER=(flutter)
fi

targets=("$@")
[ ${#targets[@]} -eq 0 ] && targets=(linux android)
version=$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
defines=()
for name in TLOM_API_URL TLOM_OIDC_AUTHORITY TLOM_OIDC_CLIENT_ID TLOM_DEV_TOOLS; do
	[ -n "${!name:-}" ] && defines+=("--dart-define=$name=${!name}")
done
mkdir -p dist

for target in "${targets[@]}"; do
	case "$target" in
		linux)
			./install.sh --bundle
			;;
		android)
			"${FLUTTER[@]}" build apk --release "${defines[@]}"
			cp build/app/outputs/flutter-apk/app-release.apk "dist/tlom-client-$version-android.apk"
			;;
		*)
			echo "unknown target: $target (linux|android)" >&2
			exit 1
			;;
	esac
done
(cd dist && sha256sum tlom-client-* >SHA256SUMS)
ls -lh dist
