#!/bin/bash
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
if (( EUID == 0 )); then
  echo "Run bloodcast setup without sudo." >&2
  exit 1
fi

dir="$HOME/Library/Application Support/Bloodcast"
cert="$dir/signing.pem"
keychain="$HOME/Library/Keychains/login.keychain-db"
if [[ -e "$cert" || -L "$cert" ]]; then
  echo "Keeping existing $cert."
  exit 0
fi

mkdir -p "$dir"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

# Keep the public certificate if the user cancels the macOS trust dialog.
pending="$dir/signing-pending.pem"
if [[ ! -e "$pending" ]]; then
  cat > cert.cnf <<'CONF'
[req]
prompt = no
distinguished_name = subject
x509_extensions = usage
[subject]
CN = Bloodcast Local Development
[usage]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
  echo "Choose a temporary passphrase. Enter it again in the macOS import dialog."
  read -r -s -p "Temporary passphrase: " pass
  echo
  if [[ -z "$pass" ]]; then echo "A passphrase is required." >&2; exit 1; fi
  # Pass the secret through file descriptors, never process arguments.
  openssl req -newkey rsa:3072 -x509 -sha256 -days 3652 -config cert.cnf \
    -keyout key.pem -out cert.pem -passout fd:3 3<<<"$pass"
  openssl pkcs12 -export -inkey key.pem -in cert.pem -out signing.p12 \
    -passin fd:3 -passout fd:4 3<<<"$pass" 4<<<"$pass"
  unset pass
  security import signing.p12 -k "$keychain" -f pkcs12 -x -T /usr/bin/codesign
  cp cert.pem "$pending"
fi

name=$(openssl x509 -in "$pending" -noout -subject -issuer -nameopt RFC2253)
expected=$(printf 'subject= CN=Bloodcast Local Development\nissuer= CN=Bloodcast Local Development')
if [[ "$name" != "$expected" || -L "$pending" ]]; then
  echo "Unexpected Bloodcast certificate at $pending." >&2
  exit 1
fi
echo "Approve code-signing trust for Bloodcast Local Development in macOS."
security add-trusted-cert -k "$keychain" -r trustRoot -p codeSign "$pending"
mv "$pending" "$cert"
echo "Bloodcast signing is ready."
