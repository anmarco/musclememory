#!/bin/zsh
# Cria (uma vez só) um certificado autoassinado de assinatura de código no
# chaveiro de login. Com ele, o build.sh assina o app sempre com a mesma
# identidade e o macOS lembra a permissão de Acessibilidade entre builds.
set -euo pipefail

NAME="MuscleMemory Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning | grep -q "$NAME"; then
  echo "Certificado '$NAME' já existe."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS="mm-$(date +%s)"

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -config "$TMP/cert.cnf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$NAME" -passout "pass:$PASS" -out "$TMP/cert.p12"

security import "$TMP/cert.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign

# Confere se o codesign aceita a identidade; se não, marca como confiável para
# assinatura de código (o macOS pede a senha).
cp /usr/bin/true "$TMP/probe"
if ! codesign --force --sign "$NAME" "$TMP/probe" 2>/dev/null; then
  echo "Marcando o certificado como confiável para assinatura de código…"
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"
  codesign --force --sign "$NAME" "$TMP/probe"
fi

echo "Pronto: '$NAME' criado. Rode scripts/build.sh de novo."
