#!/usr/bin/env bash
#
# Full PQC deployment verification and evidence capture.
#
# Run inside the RHEL-10.2-PKI distro as root:
#   bash pqc/verify-deployment.sh
#
# Evidence is written to pqc/evidence/<UTC timestamp>/ by default.
# Override with:
#   EVIDENCE_ROOT=/path/to/evidence bash pqc/verify-deployment.sh
#
# No private keys are copied into the evidence folder.

set -uo pipefail

CA_URL=https://pqc-pki.redhat.consulting:8443
INSTANCE=pqc-pki-CA
CLIENT_DB=/root/pki/pqc-pki-CA/certs_db
CLIENT_DB_PASS=/root/pki/client-db-password
CA_CERT=/root/pki/ca_signing.crt
SSL_CERT=/root/pki/sslserver.crt
MLDSA_DIR=/root/pki/mldsa-issue
KEM_BASE=/root/pki/pqc-kem
KEM_CA="$KEM_BASE/ca/kem-root-ca.crt"
DOMAINS=(
  "api.demo.redhat.consulting"
  "*.apps.demo.redhat.consulting"
  "pqc-poc.apps.demo.redhat.consulting"
)

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
EVIDENCE_ROOT=${EVIDENCE_ROOT:-$SCRIPT_DIR/evidence}
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
EVIDENCE="$EVIDENCE_ROOT/$STAMP"
LOGS="$EVIDENCE/logs"
CERTS="$EVIDENCE/certs"
mkdir -p "$LOGS" "$CERTS/ca" "$CERTS/mldsa" "$CERTS/mlkem" "$CERTS/kem-ca" "$CERTS/bundles"
mkdir -p "$EVIDENCE_ROOT"
chmod 700 "$EVIDENCE_ROOT" "$EVIDENCE"

RESULTS="$EVIDENCE/results.tsv"
printf 'area\ttest\tresult\tlog\n' > "$RESULTS"
PASS=0
FAIL=0

ok()   { local rel=${3#"$EVIDENCE/"}; printf '[ PASS ] %s\n' "$1"; printf '%s\t%s\tPASS\t%s\n' "$2" "$1" "$rel" >> "$RESULTS"; PASS=$((PASS + 1)); }
bad()  { local rel=${3#"$EVIDENCE/"}; printf '[ FAIL ] %s\n' "$1"; printf '%s\t%s\tFAIL\t%s\n' "$2" "$1" "$rel" >> "$RESULTS"; FAIL=$((FAIL + 1)); }
info() { printf '  %s\n' "$*"; }

port=19643

echo "PQC redeployment evidence"
echo "-----------------------"
info "Evidence: $EVIDENCE"

{
  echo "UTC: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "Host: $(hostname -f)"
  echo "Kernel: $(uname -a)"
  echo "OS: $(cat /etc/redhat-release)"
  echo
  openssl version -a
  echo
  pki --version
  echo
  rpm -q idm-pki-ca idm-pki-server idm-pki-tools 389-ds-base python3-lib389
  echo
  echo "ML-DSA:"
  openssl list -signature-algorithms | grep ML-DSA
  echo "ML-KEM:"
  openssl list -kem-algorithms | grep ML-KEM
} > "$EVIDENCE/environment.txt" 2>&1

echo "=== CA ==="
systemctl is-active "pki-tomcatd@$INSTANCE.service" > "$LOGS/ca-service.log" 2>&1
if grep -q '^active$' "$LOGS/ca-service.log"; then ok "CA service active" CA "$LOGS/ca-service.log"; else bad "CA service active" CA "$LOGS/ca-service.log"; fi

pki-server status "$INSTANCE" > "$LOGS/ca-status.log" 2>&1
if grep -q 'Active: True' "$LOGS/ca-status.log"; then ok "CA subsystem active" CA "$LOGS/ca-status.log"; else bad "CA subsystem active" CA "$LOGS/ca-status.log"; fi

systemctl is-enabled pki-tomcatd.target "pki-tomcatd@$INSTANCE.service" dirsrv@localhost > "$LOGS/ca-enabled.log" 2>&1
if [ "$(grep -c '^enabled$' "$LOGS/ca-enabled.log")" -eq 3 ]; then ok "CA and DS enabled at boot" CA "$LOGS/ca-enabled.log"; else bad "CA and DS enabled at boot" CA "$LOGS/ca-enabled.log"; fi

curl -sk --max-time 15 "$CA_URL/ca/admin/ca/getStatus" > "$LOGS/ca-http-status.log" 2>&1
if grep -q '"Status" : "running"' "$LOGS/ca-http-status.log"; then ok "CA status endpoint running" CA "$LOGS/ca-http-status.log"; else bad "CA status endpoint running" CA "$LOGS/ca-http-status.log"; fi

openssl x509 -in "$CA_CERT" -noout -subject -issuer -serial -dates > "$LOGS/ca-signing-summary.log" 2>&1
openssl x509 -in "$CA_CERT" -noout -text > "$LOGS/ca-signing.txt" 2>&1
if grep -q 'CN=redhat.consulting Lab PQC Root CA' "$LOGS/ca-signing-summary.log"; then ok "CA signing subject is redhat.consulting Lab PQC Root CA" CA "$LOGS/ca-signing-summary.log"; else bad "CA signing subject" CA "$LOGS/ca-signing-summary.log"; fi
if grep -q 'Public Key Algorithm: ML-DSA-65' "$LOGS/ca-signing.txt" && grep -q 'Signature Algorithm: ML-DSA-65' "$LOGS/ca-signing.txt"; then ok "CA signing key and signature are ML-DSA-65" CA "$LOGS/ca-signing.txt"; else bad "CA signing algorithms" CA "$LOGS/ca-signing.txt"; fi

openssl x509 -in "$SSL_CERT" -noout -subject -issuer -dates > "$LOGS/sslserver-summary.log" 2>&1
openssl x509 -in "$SSL_CERT" -noout -text > "$LOGS/sslserver.txt" 2>&1
if grep -q 'Public Key Algorithm: ML-DSA-65' "$LOGS/sslserver.txt" && grep -q 'DNS:pqc-pki.redhat.consulting' "$LOGS/sslserver.txt"; then ok "Tomcat SSL certificate is ML-DSA-65 with correct SAN" CA "$LOGS/sslserver.txt"; else bad "Tomcat SSL certificate" CA "$LOGS/sslserver.txt"; fi

echo "=== Admin TLS / CLI ==="
timeout 15 openssl s_client -connect pqc-pki.redhat.consulting:8443 \
  -servername pqc-pki.redhat.consulting -CAfile "$CA_CERT" \
  -verify_hostname pqc-pki.redhat.consulting \
  -sigalgs mldsa65 -tls1_3 -brief </dev/null > "$LOGS/tls-ca.log" 2>&1
if grep -q 'Signature type: mldsa65' "$LOGS/tls-ca.log" \
   && grep -q 'Verification: OK' "$LOGS/tls-ca.log" \
   && grep -q 'Negotiated TLS1.3 group: X25519MLKEM768' "$LOGS/tls-ca.log"; then
  ok "CA TLS 1.3 uses mldsa65 and X25519MLKEM768" CA "$LOGS/tls-ca.log"
else
  bad "CA TLS 1.3 handshake" CA "$LOGS/tls-ca.log"
fi

pki -d "$CLIENT_DB" -C "$CLIENT_DB_PASS" -n caadmin -U "$CA_URL" ca-user-show caadmin > "$LOGS/ca-user-show.log" 2>&1
if grep -q 'User ID: caadmin' "$LOGS/ca-user-show.log"; then ok "Admin CLI works with ML-DSA admin certificate" CA "$LOGS/ca-user-show.log"; else bad "Admin CLI" CA "$LOGS/ca-user-show.log"; fi
pki -d "$CLIENT_DB" -C "$CLIENT_DB_PASS" -n caadmin -U "$CA_URL" securitydomain-show > "$LOGS/security-domain.log" 2>&1
if grep -q 'Domain: PQC-PKI-REDHAT-CONSULTING' "$LOGS/security-domain.log"; then ok "Security domain is PQC-PKI-REDHAT-CONSULTING" CA "$LOGS/security-domain.log"; else bad "Security domain" CA "$LOGS/security-domain.log"; fi

echo "=== DS ==="
dsconf localhost backend suffix list > "$LOGS/ds-suffixes.log" 2>&1
if grep -q 'dc=redhat,dc=consulting' "$LOGS/ds-suffixes.log" \
   && grep -q 'dc=pqc-pki,dc=redhat,dc=consulting' "$LOGS/ds-suffixes.log" \
   && grep -q 'o=pqc-pki-ca-ca' "$LOGS/ds-suffixes.log"; then
  ok "DS suffixes are new" DS "$LOGS/ds-suffixes.log"
else
  bad "DS suffixes are new" DS "$LOGS/ds-suffixes.log"
fi

echo "=== ML-DSA certificates ==="
for domain in "${DOMAINS[@]}"; do
  slug=${domain//\*/wildcard}
  cert="$MLDSA_DIR/$slug.crt"
  key="$MLDSA_DIR/$slug.key"
  host=$domain
  if [[ $domain == \*.* ]]; then host="test.${domain#\*.}"; fi

  openssl x509 -in "$cert" -noout -text > "$LOGS/$slug-mldsa.txt" 2>&1
  openssl verify -CAfile "$CA_CERT" -purpose sslserver -verify_hostname "$host" "$cert" > "$LOGS/$slug-mldsa-verify.log" 2>&1
  if grep -q 'OK' "$LOGS/$slug-mldsa-verify.log"; then ok "$domain: ML-DSA chain/hostname" ML-DSA "$LOGS/$slug-mldsa-verify.log"; else bad "$domain: ML-DSA chain/hostname" ML-DSA "$LOGS/$slug-mldsa-verify.log"; fi
  if grep -q 'Public Key Algorithm: ML-DSA-65' "$LOGS/$slug-mldsa.txt" && grep -q 'Signature Algorithm: ML-DSA-65' "$LOGS/$slug-mldsa.txt"; then ok "$domain: ML-DSA-65 key/signature" ML-DSA "$LOGS/$slug-mldsa.txt"; else bad "$domain: ML-DSA-65 key/signature" ML-DSA "$LOGS/$slug-mldsa.txt"; fi
  if grep -q 'Issuer: CN=redhat.consulting Lab PQC Root CA' "$LOGS/$slug-mldsa.txt"; then ok "$domain: issuer is lab PQC root" ML-DSA "$LOGS/$slug-mldsa.txt"; else bad "$domain: issuer" ML-DSA "$LOGS/$slug-mldsa.txt"; fi

  p=$((port++))
  openssl s_server -accept "$p" -cert "$cert" -key "$key" \
    -www -tls1_3 -groups X25519MLKEM768 -quiet > "$LOGS/$slug-mldsa-server.log" 2>&1 &
  pid=$!
  sleep 1
  timeout 15 openssl s_client -connect 127.0.0.1:"$p" -tls1_3 \
    -CAfile "$CA_CERT" -verify_hostname "$host" -servername "$host" \
    -sigalgs mldsa65 -groups X25519MLKEM768 -brief </dev/null > "$LOGS/$slug-mldsa-tls.log" 2>&1
  rc=$?
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  if [ "$rc" -eq 0 ] \
     && grep -q 'Signature type: mldsa65' "$LOGS/$slug-mldsa-tls.log" \
     && grep -q 'Verification: OK' "$LOGS/$slug-mldsa-tls.log" \
     && grep -q 'Negotiated TLS1.3 group: X25519MLKEM768' "$LOGS/$slug-mldsa-tls.log"; then
    ok "$domain: TLS 1.3 mldsa65 + X25519MLKEM768" ML-DSA "$LOGS/$slug-mldsa-tls.log"
  else
    bad "$domain: TLS 1.3 handshake" ML-DSA "$LOGS/$slug-mldsa-tls.log"
  fi
done

echo "=== ML-KEM certificates ==="
openssl x509 -in "$KEM_CA" -noout -subject -issuer -dates > "$LOGS/kem-ca.log" 2>&1
if grep -q 'CN=redhat.consulting Lab ML-KEM Root CA' "$LOGS/kem-ca.log"; then ok "ML-KEM CA subject" ML-KEM "$LOGS/kem-ca.log"; else bad "ML-KEM CA subject" ML-KEM "$LOGS/kem-ca.log"; fi

for domain in "${DOMAINS[@]}"; do
  slug=${domain//\*/wildcard}
  cert="$KEM_BASE/leaves/$slug.crt"
  key="$KEM_BASE/leaves/$slug.key"
  pub="$KEM_BASE/leaves/$slug.pub"

  openssl x509 -in "$cert" -noout -text > "$LOGS/$slug-mlkem.txt" 2>&1
  openssl verify -CAfile "$KEM_CA" "$cert" > "$LOGS/$slug-mlkem-verify.log" 2>&1
  if grep -q 'OK' "$LOGS/$slug-mlkem-verify.log"; then ok "$domain: ML-KEM chain" ML-KEM "$LOGS/$slug-mlkem-verify.log"; else bad "$domain: ML-KEM chain" ML-KEM "$LOGS/$slug-mlkem-verify.log"; fi
  if grep -q 'Public Key Algorithm: ML-KEM-768' "$LOGS/$slug-mlkem.txt" && grep -q 'Signature Algorithm: ML-DSA-65' "$LOGS/$slug-mlkem.txt"; then ok "$domain: ML-KEM-768 key / ML-DSA-65 signature" ML-KEM "$LOGS/$slug-mlkem.txt"; else bad "$domain: ML-KEM algorithms" ML-KEM "$LOGS/$slug-mlkem.txt"; fi

  tmp=$(mktemp -d)
  openssl x509 -in "$cert" -pubkey -noout > "$tmp/pub.pem"
  openssl pkeyutl -encap -inkey "$tmp/pub.pem" -pubin -out "$tmp/ct.bin" -secret "$tmp/s1.bin" > "$LOGS/$slug-mlkem-kem.log" 2>&1
  openssl pkeyutl -decap -inkey "$key" -in "$tmp/ct.bin" -secret "$tmp/s2.bin" >> "$LOGS/$slug-mlkem-kem.log" 2>&1
  cmp "$tmp/s1.bin" "$tmp/s2.bin" >> "$LOGS/$slug-mlkem-kem.log" 2>&1
  rc=$?
  rm -rf "$tmp"
  if [ "$rc" -eq 0 ]; then ok "$domain: KEM encap/decap matches" ML-KEM "$LOGS/$slug-mlkem-kem.log"; else bad "$domain: KEM encap/decap" ML-KEM "$LOGS/$slug-mlkem-kem.log"; fi

  p=$((port++))
  openssl s_server -accept "$p" -cert "$cert" -key "$key" \
    -www -tls1_3 -quiet > "$LOGS/$slug-mlkem-tls-server.log" 2>&1 &
  pid=$!
  sleep 1
  if kill -0 "$pid" 2>/dev/null; then
    timeout 5 openssl s_client -connect 127.0.0.1:"$p" -tls1_3 -brief </dev/null > "$LOGS/$slug-mlkem-tls-client.log" 2>&1
    rc=$?
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  else
    wait "$pid" 2>/dev/null || true
    rc=1
    echo 'server refused KEM certificate' > "$LOGS/$slug-mlkem-tls-client.log"
  fi
  if [ "$rc" -ne 0 ] && grep -qiE 'unknown certificate type|handshake failure|no suitable signature' "$LOGS/$slug-mlkem-tls-server.log" "$LOGS/$slug-mlkem-tls-client.log"; then
    ok "$domain: ML-KEM cert rejected as TLS server" ML-KEM "$LOGS/$slug-mlkem-tls-server.log"
  else
    bad "$domain: ML-KEM cert rejected as TLS server" ML-KEM "$LOGS/$slug-mlkem-tls-server.log"
  fi
done

echo "=== Copying public artifacts ==="
cp "$CA_CERT" "$SSL_CERT" "$CERTS/ca/"
cp "$MLDSA_DIR"/*.crt "$MLDSA_DIR"/*.csr "$CERTS/mldsa/"
cp "$KEM_BASE"/leaves/*.crt "$KEM_BASE"/leaves/*.pub "$CERTS/mlkem/"
cp "$KEM_CA" "$CERTS/kem-ca/"
for domain in "${DOMAINS[@]}"; do
  slug=${domain//\*/wildcard}
  cat "$MLDSA_DIR/$slug.crt" "$CA_CERT" > "$CERTS/bundles/$slug-mldsa-chain.pem"
  cat "$KEM_BASE/leaves/$slug.crt" "$KEM_CA" > "$CERTS/bundles/$slug-mlkem-chain.pem"
done

if find "$EVIDENCE" -type f -name '*.key' | grep -q .; then
  echo "ERROR: private key found in evidence" >&2
  exit 1
fi

echo "=== Writing report ==="
{
  echo "# PQC PKI redeployment evidence"
  echo
  echo "| Item | Value |"
  echo "|---|---|"
  echo "| Generated (UTC) | $(date -u +%Y-%m-%dT%H:%M:%SZ) |"
  echo "| WSL distro | \`RHEL-10.2-PKI\` |"
  echo "| Host | \`$(hostname -f)\` |"
  echo "| Dogtag CA instance | \`pqc-pki-CA\` |"
  echo "| Security domain | \`PQC-PKI-REDHAT-CONSULTING\` |"
  echo "| Dogtag CA signing subject | \`CN=redhat.consulting Lab PQC Root CA\` |"
  echo "| Dogtag CA key/signature | ML-DSA-65 |"
  echo "| ML-KEM CA subject | \`CN=redhat.consulting Lab ML-KEM Root CA\` |"
  echo "| OpenSSL | \`$(openssl version)\` |"
  echo
  echo "## Summary"
  echo
  echo "**$PASS passed, $FAIL failed.**"
  echo
  echo "The Dogtag CA itself uses an ML-DSA-65 signing key, and its"
  echo "\`caMLDSAServerCert\` profile issued ML-DSA-65 server certificates for"
  echo "all three names. The CA TLS endpoint uses an ML-DSA-65 certificate;"
  echo "TLS 1.3 negotiated \`mldsa65\` authentication and \`X25519MLKEM768\`"
  echo "key exchange."
  echo
  echo "ML-KEM certificates are issued by a separate ML-DSA root CA because"
  echo "Dogtag 11.9 has ML-DSA enrollment profiles but no ML-KEM profile."
  echo "They are KEM-only and the TLS-server rejection test proves it."
  echo
  echo "## Test matrix"
  echo
  echo "| Area | Test | Result | Evidence |"
  echo "|---|---|---|---|"
  awk -F'\t' 'NR > 1 {printf "| %s | %s | **%s** | [%s](%s) |\n", $1, $2, $3, $4, $4}' "$RESULTS"
  echo
  echo "## Certificates"
  echo
  echo "| Domain | Type | Serial | Issuer | Key | Signature | Not after |"
  echo "|---|---|---|---|---|---|---|"
  for domain in "${DOMAINS[@]}"; do
    slug=${domain//\*/wildcard}
    for type in mldsa mlkem; do
      if [ "$type" = mldsa ]; then
        cert="$MLDSA_DIR/$slug.crt"
      else
        cert="$KEM_BASE/leaves/$slug.crt"
      fi
      serial=$(openssl x509 -in "$cert" -noout -serial | cut -d= -f2)
      issuer=$(openssl x509 -in "$cert" -noout -issuer | cut -d= -f2-)
      pub=$(openssl x509 -in "$cert" -noout -text | sed -n 's/^ *Public Key Algorithm: //p' | head -n 1)
      sig=$(openssl x509 -in "$cert" -noout -text | sed -n 's/^ *Signature Algorithm: //p' | head -n 1)
      notafter=$(openssl x509 -in "$cert" -noout -enddate | cut -d= -f2)
      echo "| \`$domain\` | ${type^^} | \`$serial\` | $issuer | $pub | $sig | $notafter |"
    done
  done
  echo
  echo "## Reproduce"
  echo
  echo '```bash'
  echo 'systemctl status pki-tomcatd@pqc-pki-CA.service'
  echo 'pki-server status pqc-pki-CA'
  echo 'curl -sk https://pqc-pki.redhat.consulting:8443/ca/admin/ca/getStatus'
  echo 'openssl x509 -in /root/pki/ca_signing.crt -noout -subject -issuer'
  echo '```'
  echo
  echo "Integrity:"
  echo
  echo '```bash'
  echo 'cd <this directory>'
  echo 'sha256sum -c SHA256SUMS'
  echo '```'
} > "$EVIDENCE/REPORT.md"

find "$EVIDENCE" -type f \( -name '*.crt' -o -name '*.pem' -o -name '*.pub' \) -exec chmod 644 {} + 2>/dev/null || true
chmod 644 "$EVIDENCE/REPORT.md" "$EVIDENCE/results.tsv" "$EVIDENCE/environment.txt" 2>/dev/null || true
(
  cd "$EVIDENCE" || exit 1
  find . -type f ! -name SHA256SUMS -exec sha256sum {} + | sort > SHA256SUMS
)

echo
echo "Evidence: $EVIDENCE"
echo "Report:   $EVIDENCE/REPORT.md"
echo "Summary:  $PASS passed, $FAIL failed"
if [ "$FAIL" -gt 0 ]; then exit 1; fi
