#!/bin/bash
# Creates a self-signed code-signing certificate in the login keychain, so macOS sees every local build as the same app.
# It is not added to the system's trusted certificates. Remove it any time in Keychain Access.
set -euo pipefail
name="Daydeck Local Signing"
keychain="$HOME/Library/Keychains/login.keychain-db"
if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    echo "Already set up: $name"
    exit 0
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
chmod 700 "$work"
cat > "$work/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/cert.cnf" \
    -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
# The passphrase only protects the temporary file between these two commands.
pass="$(/usr/bin/openssl rand -hex 16)"
PASS="$pass" /usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -name "$name" \
    -out "$work/identity.p12" -passout env:PASS
# Only codesign may use the key without asking.
security import "$work/identity.p12" -k "$keychain" -P "$pass" -T /usr/bin/codesign >/dev/null
echo "Created: $name"
