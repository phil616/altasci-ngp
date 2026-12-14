#!/usr/bin/env bash
# AltasCI NGP - TEST ONLY. Create a short-lived pure-PQC CA and HTTPS certificate.
set -euo pipefail
umask 077
export LC_ALL=C

SSL=${OPENSSL_BIN:-openssl}
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
command -v "$SSL" >/dev/null 2>&1 || die "OpenSSL not found: $SSL"
SSL=$(realpath -- "$(command -v "$SSL")")
"$SSL" version
algorithms=$("$SSL" list -signature-algorithms) || die 'Cannot list signature algorithms.'
for alg in ML-DSA-65 ML-DSA-87; do
    grep -Fqi "$alg" <<< "$algorithms" || die "Missing $alg (use OpenSSL 3.5+)."
done

printf '\nTEST ONLY - CA valid for 7 days; server certificate valid for 1 day.\n'
read -r -p 'CA directory [/root/pqc-ca]: ' CA_DIR
CA_DIR=${CA_DIR:-/root/pqc-ca}
[[ $CA_DIR == /* ]] || die 'Use an absolute directory path.'
# Refuse existing directories, files and symlinks; never overwrite an existing CA.
mkdir -m 700 -- "$CA_DIR" || die 'Cannot create a new directory (parent must exist).'
CA_DIR=$(cd -- "$CA_DIR" && pwd -P)
cd -- "$CA_DIR"

printf '\n[1/3] Create ML-DSA-87 TEST root CA\n'
"$SSL" genpkey -algorithm ML-DSA-87 -out ca.key.pem
"$SSL" req -new -x509 -config /dev/null -key ca.key.pem -out ca.crt.pem \
    -days 7 -subj '/O=AltasCI TEST ONLY/CN=AltasCI PQC TEST Root CA' \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
    -addext 'keyUsage=critical,keyCertSign,cRLSign' \
    -addext 'subjectKeyIdentifier=hash'

valid_domain() {
    local label
    local -a labels
    [[ ${#1} -le 253 && $1 =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ && $1 != *..* && ! $1 =~ ^[0-9.]+$ ]] || return 1
    IFS=. read -ra labels <<< "$1"
    for label in "${labels[@]}"; do
        [[ ${#label} -le 63 && $label != -* && $label != *- ]] || return 1
    done
}
printf '\n[2/3] Issue ML-DSA-65 HTTPS certificate\n'
while true; do
    read -r -p 'HTTPS DNS name (e.g. pqc-test.altasci.com): ' DOMAIN || die 'No DNS name entered; CA files retained.'
    if valid_domain "$DOMAIN"; then break; fi
    printf 'Enter an ASCII DNS name only (no URL, port, wildcard or IP).\n' >&2
done
CN=$DOMAIN
if ((${#CN} > 64)); then CN='AltasCI PQC TEST Server'; fi
"$SSL" genpkey -algorithm ML-DSA-65 -out server.key.pem
"$SSL" req -new -config /dev/null -key server.key.pem -out server.csr.pem \
    -subj "/O=AltasCI TEST ONLY/CN=$CN"
cat > server.ext <<EXT
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth
subjectAltName=DNS:$DOMAIN
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
EXT
"$SSL" x509 -req -in server.csr.pem -CA ca.crt.pem -CAkey ca.key.pem \
    -set_serial "0x01$("$SSL" rand -hex 15)" -days 1 \
    -extfile server.ext -out server.crt.pem
chmod 600 ca.key.pem server.key.pem

printf '\n[3/3] Verify the server certificate against the TEST CA\n'
"$SSL" verify -no-CApath -no-CAstore -CAfile ca.crt.pem \
    -purpose sslserver -verify_hostname "$DOMAIN" server.crt.pem
for cert in ca.crt.pem server.crt.pem; do
    printf '\n%s\n' "$cert"
    "$SSL" x509 -in "$cert" -noout -subject -issuer -dates
done
printf '\nDone. Files: %s\n' "$CA_DIR"
printf 'NGINX certificate: %s/server.crt.pem\n' "$CA_DIR"
printf 'NGINX private key: %s/server.key.pem\n' "$CA_DIR"
printf 'Client trust anchor: %s/ca.crt.pem\n' "$CA_DIR"
printf 'NGINX server_name: %s\n' "$DOMAIN"
printf 'TEST ONLY: keys are unencrypted; do not install this CA in production trust stores.\n'
