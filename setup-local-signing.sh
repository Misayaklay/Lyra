#!/bin/bash
# One local, non-CA code signing identity. Never distribute the private key.
set -euo pipefail
umask 077
config="$HOME/Library/Application Support/Lyra/Signing"
name="Lyra Local Code Signing"
keychain="$HOME/Library/Keychains/login.keychain-db"
mkdir -p "$config"
if [[ -s "$config/identity" ]]; then
    echo "Lyra 已配置本机签名，不会替换现有证书。"
    exit 0
fi
if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    echo "发现同名证书，已停止。请先核对登录钥匙串中的证书。" >&2
    exit 1
fi
tmp=$(mktemp -d "${TMPDIR:-/tmp}/lyra-signing.XXXXXXXX")
trap 'rm -f "$tmp/request.cnf" "$tmp/key.pem" "$tmp/cert.pem" "$tmp/local.p12"; rmdir "$tmp"' EXIT
cat > "$tmp/request.cnf" <<CONF
[req]
prompt = no
distinguished_name = dn
x509_extensions = signing
[dn]
CN = $name
[signing]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CONF
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -sha256 -config "$tmp/request.cnf" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem"
fingerprint=$(/usr/bin/openssl x509 -in "$tmp/cert.pem" -noout -sha1 -fingerprint | cut -d= -f2 | tr -d :)
[[ "$fingerprint" =~ ^[A-Fa-f0-9]{40}$ ]]
export LYRA_ONETIME=$(/usr/bin/openssl rand -hex 32)
/usr/bin/openssl pkcs12 -export -in "$tmp/cert.pem" -inkey "$tmp/key.pem" -name "$name" \
    -certpbe PBE-SHA1-3DES -passout env:LYRA_ONETIME -out "$tmp/local.p12"
/usr/bin/security import "$tmp/local.p12" -k "$keychain" -f pkcs12 -P "$LYRA_ONETIME" -x -T /usr/bin/codesign
printf '%s\n' "$fingerprint" > "$config/identity"
echo "Lyra 已保存本机签名证书指纹。"
