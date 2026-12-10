#!/bin/bash
# Signe l'app et l'envoie à App Store Connect (TestFlight).
# Utilise la signature « cloud » d'Apple : aucun certificat à gérer à la main.
# Variables requises : ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8
set -euo pipefail
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_KEY_P8:?}"
# Numéro de version basé sur la date UTC : toujours croissant, sur GitHub comme sur Codemagic
BUILD="${BUILD:-$(date -u +%Y%m%d.%H%M)}"
TMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
KEY="$TMP/AuthKey_${ASC_KEY_ID}.p8"
printf '%s\n' "$ASC_KEY_P8" > "$KEY"
trap 'rm -f "$KEY"' EXIT
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# 1. Archive non signée
xcodebuild -project MetreAR.xcodeproj -scheme MetreAR -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$TMP/MetreAR.xcarchive" \
  CURRENT_PROJECT_VERSION="$BUILD" CODE_SIGNING_ALLOWED=NO archive

# 2. Export signé par Apple (certificat de distribution géré dans le cloud) et envoi
cat > "$TMP/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>8SULGV3RJN</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$TMP/MetreAR.xcarchive" \
  -exportOptionsPlist "$TMP/export.plist" -exportPath "$TMP/export" "${AUTH[@]}"
echo "Version $BUILD envoyée à App Store Connect."
