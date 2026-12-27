#!/usr/bin/env bash
# Builds the app and installs it on the connected iPhone.
# Needs APPLE_TEAM_ID, SPOTIFY_CLIENT_ID and SPOTIFY_REDIRECT_URI in .env (not in version control).
# Before installing: stop the 行程 in the app and swipe the app away.
set -euo pipefail
cd "$(dirname "$0")/.."

setting() {
  grep -E "^$1=" .env 2>/dev/null | tail -n1 | cut -d= -f2- | tr -d "'\"" || true
}
team=$(setting APPLE_TEAM_ID)
spotify_client_id=$(setting SPOTIFY_CLIENT_ID)
spotify_redirect_uri=$(setting SPOTIFY_REDIRECT_URI)
for name in team spotify_client_id spotify_redirect_uri; do
  if [[ -z "${!name}" ]]; then
    echo "A required setting is missing from .env (APPLE_TEAM_ID, SPOTIFY_CLIENT_ID, SPOTIFY_REDIRECT_URI)" >&2
    exit 1
  fi
done

derived="${DERIVED_DATA:-build/DerivedData}"
log="$derived/build.log"
mkdir -p "$derived"
xcodegen generate --quiet
if ! xcodebuild -project LyricsCard.xcodeproj -scheme LyricsCard -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath "$derived" \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$team" SPOTIFY_CLIENT_ID="$spotify_client_id" SPOTIFY_REDIRECT_URI="$spotify_redirect_uri" build > "$log" 2>&1; then
  grep -E "error:|BUILD" "$log" >&2 || tail -n 20 "$log" >&2
  echo "Build failed; nothing installed. Full log: $log" >&2
  exit 1
fi
echo "** BUILD SUCCEEDED **"

app="$derived/Build/Products/Debug-iphoneos/LyricsCard.app"

if [[ "${1:-}" == "--no-install" ]]; then
  echo "Built $app"
  exit 0
fi
# Xcode 16.4 cannot install on this iPhone model, so use the plain install channel.
uvx --quiet pymobiledevice3 apps install "$app" 2>&1 | tail -n 2
