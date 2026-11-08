#!/usr/bin/env bash
# Release build guard. Refuses to build unless the dart-define file exists and
# has non-empty SUPABASE_URL, SUPABASE_ANON_KEY and GOOGLE_SERVER_CLIENT_ID.
# A build without them compiles fine and silently hides Groups and breaks
# Google sign-in, so the check lives here instead of in someone's memory.
#
# Usage: tool/build_release.sh [path/to/defines.json]   (default env/prod.json)
set -euo pipefail

cd "$(dirname "$0")/.."
defines="${1:-env/prod.json}"

if [[ ! -f "$defines" ]]; then
  echo "error: $defines not found. Copy env/example.json and fill it in." >&2
  exit 1
fi

missing=()
for key in SUPABASE_URL SUPABASE_ANON_KEY GOOGLE_SERVER_CLIENT_ID; do
  # Extract the string value of "key": "value" without needing jq.
  value="$(sed -n -E "s/.*\"$key\"[[:space:]]*:[[:space:]]*\"([^\"]*)\".*/\1/p" "$defines" | head -n1)"
  if [[ -z "${value// /}" || "$value" == *YOUR-* ]]; then
    missing+=("$key")
  fi
done

if (( ${#missing[@]} > 0 )); then
  echo "error: $defines is missing or has placeholder values for: ${missing[*]}" >&2
  exit 1
fi

version="$(sed -n -E 's/^version:[[:space:]]*([^[:space:]]+).*/\1/p' pubspec.yaml | head -n1)"
version="${version%%+*}"
if [[ -z "$version" ]]; then
  echo "error: could not read version from pubspec.yaml" >&2
  exit 1
fi

echo "Building $version with $defines"
flutter build apk --release --split-per-abi --obfuscate \
  "--split-debug-info=build/symbols/$version" \
  "--dart-define-from-file=$defines"

echo "Done. Archive build/symbols/$version with the APKs (see SETUP.md § 3e)."
