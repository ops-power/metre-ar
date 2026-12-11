#!/bin/bash
# Signe l'app et l'envoie à App Store Connect (TestFlight).
# Utilise la signature « cloud » d'Apple : aucun certificat à gérer à la main.
# Variables requises : ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8
set -euo pipefail
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_KEY_P8:?}"
# Numéro de version basé sur la date UTC : toujours croissant, sur GitHub comme sur Codemagic
BUILD="${BUILD:-$(date -u +%Y%m%d.%H%M)}"
# Enlève espaces, retours à la ligne et guillemets collés par erreur autour des identifiants
ASC_KEY_ID=$(printf '%s' "$ASC_KEY_ID" | tr -d ' \r\n\t"')
ASC_ISSUER_ID=$(printf '%s' "$ASC_ISSUER_ID" | tr -d ' \r\n\t"' | tr 'A-F' 'a-f')
echo "ASC_KEY_ID : ${#ASC_KEY_ID} caractères (attendu : 10)"
echo "ASC_ISSUER_ID : ${#ASC_ISSUER_ID} caractères (attendu : 36, format xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx)"
[[ "$ASC_KEY_ID" =~ ^[A-Z0-9]{10}$ ]] || echo "ATTENTION : ASC_KEY_ID n'a pas le format d'un identifiant de clé Apple."
[[ "$ASC_ISSUER_ID" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || echo "ATTENTION : ASC_ISSUER_ID n'a pas le format d'un identifiant d'émetteur Apple."
TMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
KEY="$TMP/AuthKey_${ASC_KEY_ID}.p8"
# Reconstruit la clé au format PEM, même si les retours à la ligne ont été perdus au collage
BODY=$(printf '%s' "$ASC_KEY_P8" | tr -d '\r' \
  | sed -e 's/-----BEGIN PRIVATE KEY-----//g' -e 's/-----END PRIVATE KEY-----//g' -e 's/\\n//g' | tr -d ' \n\t"')
{ echo "-----BEGIN PRIVATE KEY-----"; printf '%s\n' "$BODY" | fold -w 64; echo "-----END PRIVATE KEY-----"; } > "$KEY"
valid_b64() { printf '%s' "$1" | base64 -D > /dev/null 2>&1 || printf '%s' "$1" | base64 -d > /dev/null 2>&1; }
if [ ${#BODY} -lt 100 ] || ! valid_b64 "$BODY"; then
  echo "ERREUR : ASC_KEY_P8 ne contient pas une clé .p8 valide (${#BODY} caractères après nettoyage)."
  echo "Recollez tout le contenu du fichier AuthKey_XXXX.p8 ouvert dans le Bloc-notes."
  exit 1
fi
echo "Clé .p8 lue (${#BODY} caractères, une clé Apple en fait environ 180 à 200)."
trap 'rm -f "$KEY"' EXIT

# Vérifie la connexion à App Store Connect avant de compiler (outil préinstallé sur Codemagic)
if command -v app-store-connect > /dev/null; then
  echo "Test de connexion à App Store Connect..."
  if app-store-connect apps list --issuer-id "$ASC_ISSUER_ID" --key-id "$ASC_KEY_ID" --private-key "@file:$KEY" \
       --bundle-id-identifier com.opspower.metrear > "$TMP/asc.log" 2>&1; then
    echo "Connexion OK. App trouvée :"; grep -iE "name|bundle" "$TMP/asc.log" | head -4
  else
    echo "ÉCHEC de connexion à App Store Connect :"; tail -n 8 "$TMP/asc.log"; exit 1
  fi
fi
LOG="$TMP/xcodebuild.log"
# En cas d'échec : afficher clairement les lignes d'erreur à la fin du journal
fail() {
  echo ""
  echo "================ ERREURS ($1) ================"
  grep -E "error:|Error |rror Domain|failed|No profiles|No signing|not authorized|Cloud signing|requires a development team" "$LOG" | grep -v "^ *export " | tail -n 30 || tail -n 30 "$LOG"
  echo "=============================================="
  exit 1
}
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# 1. Archive non signée
xcodebuild -project MetreAR.xcodeproj -scheme MetreAR -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$TMP/MetreAR.xcarchive" \
  CURRENT_PROJECT_VERSION="$BUILD" CODE_SIGNING_ALLOWED=NO archive > "$LOG" 2>&1 || fail "archive"
echo "Archive OK (version $BUILD)"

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
  -exportOptionsPlist "$TMP/export.plist" -exportPath "$TMP/export" "${AUTH[@]}" > "$LOG" 2>&1 || fail "signature et envoi"
tail -n 15 "$LOG"
echo "Version $BUILD envoyée à App Store Connect."
