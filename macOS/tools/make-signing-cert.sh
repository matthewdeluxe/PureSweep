#!/bin/bash
# Creates the free "PureSweep Self-Signed" code-signing certificate in your login keychain.
# build.sh uses it automatically. Run this once, on the Mac you build releases on.
#
# Why: an ad-hoc signature changes with every build, so macOS treats each version as a new app and
# forgets its permissions (Full Disk Access, folder access, Finder automation). A fixed certificate
# keeps the app's identity stable across versions. It does not replace notarization: Gatekeeper
# still asks once after a download.
#
# Back the certificate up afterwards (Keychain Access → My Certificates → right-click it → Export).
# If it is lost and you make a new one, users have to grant PureSweep's permissions one more time.
set -euo pipefail
NAME="PureSweep Self-Signed"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then
    echo "\"$NAME\" is already in your keychain. Import your backup on a new Mac instead of making another." >&2
    exit 1
fi

W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
cat > "$W/cfg" <<CFG
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CFG
# macOS's own LibreSSL writes a .p12 that `security import` accepts (newer OpenSSL needs -legacy).
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 \
    -keyout "$W/key.pem" -out "$W/cert.pem" -config "$W/cfg" 2>/dev/null
P="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl pkcs12 -export -inkey "$W/key.pem" -in "$W/cert.pem" -name "$NAME" -out "$W/id.p12" -passout "pass:$P"
security import "$W/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$P" -T /usr/bin/codesign -f pkcs12
echo "Created \"$NAME\" (valid 10 years). Back it up from Keychain Access."
