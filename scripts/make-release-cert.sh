#!/bin/zsh
# Cria (uma vez só) o certificado autoassinado com que o CI assina os releases.
# Com a mesma identidade em todo release, o macOS mantém a permissão de
# Acessibilidade entre updates.
#
#   scripts/make-release-cert.sh [pasta]    (padrão: ~/MuscleMemory-release-cert)
#
# Gera release.p12 e a senha na pasta indicada (fora do repositório; guarde
# bem: perder o .p12 faz os usuários concederem a Acessibilidade de novo) e
# mostra os comandos para cadastrá-lo como secret do GitHub.
set -euo pipefail

NAME="MuscleMemory Release"
DIR="${1:-$HOME/MuscleMemory-release-cert}"

if [[ -e "$DIR/release.p12" ]]; then
  echo "Já existe $DIR/release.p12; não vou sobrescrever."
  exit 1
fi
mkdir -p "$DIR"
chmod 700 "$DIR"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS="$(/usr/bin/openssl rand -hex 24)"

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

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 \
  -config "$TMP/cert.cnf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$NAME" -passout "pass:$PASS" -out "$DIR/release.p12"
print -rn -- "$PASS" > "$DIR/release.p12.password"
chmod 600 "$DIR/release.p12" "$DIR/release.p12.password"

cat <<EOF
Pronto: $DIR/release.p12 (senha em release.p12.password).

Para o CI de release usar, cadastre os secrets do repositório:

  base64 -i "$DIR/release.p12" | gh secret set MM_SIGNING_P12
  gh secret set MM_SIGNING_P12_PASSWORD < "$DIR/release.p12.password"
EOF
