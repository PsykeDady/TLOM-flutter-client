#!/usr/bin/env bash
# Builds release artifacts on a Linux host and collects them in dist/.
#   tool/build.sh [linux] [android]        (default: both)
# Server defaults can be baked in:  TLOM_API_URL=… TLOM_OIDC_AUTHORITY=… TLOM_OIDC_CLIENT_ID=… tool/build.sh
# Windows/macOS/iOS need their own host OS: see README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

export PATH="${FLUTTER_HOME:-$HOME/development/flutter}/bin:$PATH"
command -v flutter >/dev/null || { echo "flutter not found (set FLUTTER_HOME)" >&2; exit 1; }

targets=("$@"); [ ${#targets[@]} -eq 0 ] && targets=(linux android)
version=$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
defines=()
for name in TLOM_API_URL TLOM_OIDC_AUTHORITY TLOM_OIDC_CLIENT_ID TLOM_DEV_TOOLS; do
  [ -n "${!name:-}" ] && defines+=("--dart-define=$name=${!name}")
done
mkdir -p dist

for target in "${targets[@]}"; do
  case "$target" in
    linux)
      flutter build linux --release "${defines[@]}"
      tar -C build/linux/x64/release --transform "s,^bundle,tlom-client-$version-linux-x64," \
        -czf "dist/tlom-client-$version-linux-x64.tar.gz" bundle
      ;;
    android)
      flutter build apk --release "${defines[@]}"
      cp build/app/outputs/flutter-apk/app-release.apk "dist/tlom-client-$version-android.apk"
      ;;
    *) echo "unknown target: $target (linux|android)" >&2; exit 1 ;;
  esac
done
(cd dist && sha256sum tlom-client-* > SHA256SUMS)
ls -lh dist
