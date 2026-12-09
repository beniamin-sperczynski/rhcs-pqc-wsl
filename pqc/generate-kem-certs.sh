#!/usr/bin/env bash
#
# Generate ML-KEM-768 certificates for the PQC lab.
#
# Dogtag 11.9 has ML-DSA enrollment profiles but no ML-KEM profile, so this
# script creates a separate ML-DSA-65 root CA with OpenSSL and issues
# ML-KEM-768 certificates signed by it.
#
# Default output: /root/pki/pqc-kem
#
# Usage:
#   sudo bash pqc/generate-kem-certs.sh
#   sudo bash pqc/generate-kem-certs.sh \
#     api.demo.redhat.consulting '*.apps.demo.redhat.consulting'
#
# Environment overrides:
#   BASE_DIR, CA_CN, CA_DAYS, LEAF_DAYS, MLDSA_ALG, MLKEM_ALG

set -euo pipefail
umask 077

BASE=${BASE_DIR:-/root/pki/pqc-kem}
CA_CN=${CA_CN:-"redhat.consulting Lab ML-KEM Root CA"}
CA_DAYS=${CA_DAYS:-3650}
LEAF_DAYS=${LEAF_DAYS:-90}
MLDSA_ALG=${MLDSA_ALG:-ML-DSA-65}
MLKEM_ALG=${MLKEM_ALG:-ML-KEM-768}

if [ "$#" -gt 0 ]; then
  DOMAINS=("$@")
else
  DOMAINS=(
    "api.demo.redhat.consulting"
    "*.apps.demo.redhat.consulting"
    "pqc-poc.apps.demo.redhat.consulting"
  )
fi

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
info() { printf '  %s\n' "$*"; }

command -v openssl >/dev/null 2>&1 || die "openssl is required"
openssl list -signature-algorithms 2>/dev/null | grep -q -- "$MLDSA_ALG" \
  || die "$MLDSA_ALG is unavailable; OpenSSL 3.5+ is required"
openssl list -kem-algorithms 2>/dev/null | grep -q -- "$MLKEM_ALG" \
  || die "$MLKEM_ALG is unavailable; OpenSSL 3.5+ is required"

for domain in "${DOMAINS[@]}"; do
  [[ $domain =~ ^(\*\.)?[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] \
    || die "invalid domain name: $domain"
done

info "OpenSSL: $(openssl version)"
info "Output:  $BASE"
info "CA:      $CA_CN ($MLDSA_ALG, $CA_DAYS days)"
info "Leaves:  $LEAF_DAYS days ($MLKEM_ALG)"
printf '\n'

mkdir -p "$BASE/ca" "$BASE/leaves" "$BASE/bundles"
chmod 700 "$BASE" "$BASE/ca" "$BASE/leaves" "$BASE/bundles"

CA_KEY="$BASE/ca/kem-root-ca.key"
CA_CRT="$BASE/ca/kem-root-ca.crt"

if [ ! -e "$CA_KEY" ] && [ ! -e "$CA_CRT" ]; then
  echo "=== Creating ML-DSA KEM root CA ==="
  openssl genpkey -algorithm "$MLDSA_ALG" -out "$CA_KEY"
  openssl req -new -x509 -key "$CA_KEY" -out "$CA_CRT" -days "$CA_DAYS" \
    -subj "/CN=$CA_CN" \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
    -addext 'keyUsage=critical,keyCertSign,cRLSign' \
    -addext 'subjectKeyIdentifier=hash'
elif [ ! -s "$CA_KEY" ] || [ ! -s "$CA_CRT" ]; then
  die "incomplete CA material: restore both $CA_KEY and $CA_CRT, or remove both"
fi

chmod 600 "$CA_KEY"
chmod 644 "$CA_CRT"

openssl x509 -in "$CA_CRT" -noout -text | grep -q "Public Key Algorithm: $MLDSA_ALG" \
  || die "existing CA key is not $MLDSA_ALG; move $BASE/ca aside and rerun"
if ! openssl x509 -in "$CA_CRT" -checkend $((30 * 86400)) -noout; then
  die "CA expires within 30 days; rotate the CA before issuing more leaves"
fi

echo "=== Issuing $MLKEM_ALG certificates ==="
for domain in "${DOMAINS[@]}"; do
  slug=${domain//\*/wildcard}
  key="$BASE/leaves/$slug.key"
  pub="$BASE/leaves/$slug.pub"
  crt="$BASE/leaves/$slug.crt"
  ext="$BASE/leaves/$slug.ext"

  echo "=== $domain ==="
  openssl genpkey -algorithm "$MLKEM_ALG" -out "$key"
  openssl pkey -in "$key" -pubout -out "$pub"

  # A CSR must be signed. ML-KEM cannot sign, so use a temporary ML-DSA key
  # and force the ML-KEM public key into the certificate with -force_pubkey.
  tmpdir=$(mktemp -d "$BASE/leaves/.template.XXXXXX")
  openssl genpkey -algorithm "$MLDSA_ALG" -out "$tmpdir/template.key"
  openssl req -new -key "$tmpdir/template.key" \
    -out "$tmpdir/template.csr" -subj "/CN=$domain"

  cat > "$ext" <<EOF
basicConstraints=critical,CA:FALSE
keyUsage=critical,keyEncipherment
subjectAltName=DNS:$domain
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
EOF

  openssl x509 -req -in "$tmpdir/template.csr" \
    -CA "$CA_CRT" -CAkey "$CA_KEY" \
    -set_serial "0x$(openssl rand -hex 16)" \
    -days "$LEAF_DAYS" -extfile "$ext" \
    -force_pubkey "$pub" -out "$crt"
  rm -rf "$tmpdir"

  openssl verify -CAfile "$CA_CRT" "$crt"
  openssl x509 -in "$crt" -noout -subject -issuer -serial -dates
  openssl x509 -in "$crt" -noout -text \
    | grep -E 'Signature Algorithm|Public Key Algorithm|DNS:' | head -n 6

  # KEM self-test with the public key extracted from the certificate.
  tmpdir=$(mktemp -d)
  openssl x509 -in "$crt" -pubkey -noout > "$tmpdir/pub.pem"
  openssl pkeyutl -encap -inkey "$tmpdir/pub.pem" -pubin \
    -out "$tmpdir/ct.bin" -secret "$tmpdir/s1.bin"
  openssl pkeyutl -decap -inkey "$key" -in "$tmpdir/ct.bin" \
    -secret "$tmpdir/s2.bin"
  cmp "$tmpdir/s1.bin" "$tmpdir/s2.bin" \
    || die "ML-KEM encapsulation/decapsulation mismatch for $domain"
  rm -rf "$tmpdir"

  cat "$crt" "$CA_CRT" > "$BASE/bundles/$slug-mlkem-chain.pem"
  info "$domain -> leaves/$slug.crt (KEM-only)"
done

printf '\n'
echo "ML-KEM CA:"
openssl x509 -in "$CA_CRT" -noout -subject -issuer -dates
echo "Artifacts: $BASE"
echo "ML-KEM certificates are KEM-only; they cannot sign a TLS CertificateVerify."
