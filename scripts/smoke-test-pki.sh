#!/usr/bin/env bash
#
# PQC lab — functional smoke test (upstream Dogtag)
#
# Run inside the deployed distro as root:
#   bash scripts/smoke-test-pki.sh
#
# Exit codes: 0 = all checks passed, 1 = one or more checks failed, 2 = usage error.

set -u

PASS=0
FAIL=0

ok()  { printf '[ PASS ] %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '[ FAIL ] %s\n' "$*"; FAIL=$((FAIL + 1)); }
info() { printf '[ INFO ] %s\n' "$*"; }

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this script as root." >&2
    exit 2
fi

CA_INSTANCE=${CA_INSTANCE:-pqc-pki-CA}
PKI_DB=${PKI_DB:-/root/pki/pqc-pki-CA/certs_db}
PKI_DB_PASS=${PKI_DB_PASS:-/root/pki/client-db-password}
PKI_BASE_URL=${PKI_BASE_URL:-https://pqc-pki.redhat.consulting:8443}
DS_TRUST=${DS_TRUST:-/root/pki/ds_ca.pem}
DM_PASS=${DM_PASS:-/root/pki/dm-password}
CA_CERT=${CA_CERT:-/root/pki/ca_signing.crt}

PKI=(pki -d "$PKI_DB" -C "$PKI_DB_PASS" -n caadmin -U "$PKI_BASE_URL")

echo "PQC lab smoke test (upstream Dogtag)"
echo "-----------------------"
info "CA instance: $CA_INSTANCE"
info "CA URL:      $PKI_BASE_URL"

# ---------------------------------------------------------------- tooling
missing=0
for cmd in dsctl pki curl ldapsearch systemctl openssl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        bad "required command not found: $cmd"
        missing=1
    fi
done
if [ "$missing" -eq 1 ]; then
    echo "Summary: $PASS passed, $FAIL failed"
    exit 1
fi

# ---------------------------------------------------------------- services
if dsctl localhost status 2>/dev/null | grep -q 'is running'; then
    ok "Directory Server instance 'localhost' is running"
else
    bad "Directory Server instance 'localhost' is not running"
fi

if [ "$(systemctl is-active "pki-tomcatd@${CA_INSTANCE}.service" 2>/dev/null)" = "active" ]; then
    ok "CA instance unit is active"
else
    bad "CA instance unit is not active"
fi

if [ "$(systemctl is-enabled pki-tomcatd.target 2>/dev/null)" = "enabled" ]; then
    ok "pki-tomcatd.target is enabled for boot"
else
    bad "pki-tomcatd.target is not enabled; the CA will not start at boot"
fi

if [ "$(systemctl is-enabled "pki-tomcatd@${CA_INSTANCE}.service" 2>/dev/null)" = "enabled" ]; then
    ok "CA instance unit is enabled for boot"
else
    bad "CA instance unit is not enabled for boot"
fi

# ---------------------------------------------------------------- CA endpoint
status=$(curl -sk --max-time 15 "${PKI_BASE_URL}/ca/admin/ca/getStatus" 2>/dev/null || true)
if grep -q '"Status" : "running"' <<<"$status"; then
    ok "CA status endpoint reports running"
else
    bad "CA status endpoint did not report running"
fi

if [ -s "$CA_CERT" ] && openssl x509 -in "$CA_CERT" -noout -text 2>/dev/null \
    | grep -q 'Public Key Algorithm: ML-DSA-65'; then
    ok "CA signing certificate is ML-DSA-65"
else
    bad "CA signing certificate is missing or not ML-DSA-65"
fi

# ---------------------------------------------------------------- admin CLI
if "${PKI[@]}" ca-user-show caadmin >/dev/null 2>&1; then
    ok "Admin certificate can query the CA (ca-user-show caadmin)"
else
    bad "Admin certificate cannot query the CA (ca-user-show caadmin)"
fi

if "${PKI[@]}" securitydomain-show >/dev/null 2>&1; then
    ok "Security domain is visible to the admin"
else
    bad "Security domain is not visible to the admin"
fi

# ---------------------------------------------------------------- LDAPS
if [ ! -r "$DS_TRUST" ] || [ ! -r "$DM_PASS" ]; then
    bad "LDAPS trust file or Directory Manager password file is missing"
else
    if ldapsearch -x -H ldaps://pqc-pki.redhat.consulting:636 \
            -o tls_cacert="$DS_TRUST" -y "$DM_PASS" \
            -b dc=redhat,dc=consulting -s base dn 2>/dev/null | grep -q 'result: 0 Success'; then
        ok "LDAPS search succeeds against dc=redhat,dc=consulting"
    else
        bad "LDAPS search failed against dc=redhat,dc=consulting"
    fi

    if ldapsearch -x -H ldaps://pqc-pki.redhat.consulting:636 \
            -o tls_cacert="$DS_TRUST" -y "$DM_PASS" \
            -b dc=pqc-pki,dc=redhat,dc=consulting -s base dn 2>/dev/null | grep -q 'result: 0 Success'; then
        ok "LDAPS search succeeds against the CA suffix"
    else
        bad "LDAPS search failed against the CA suffix"
    fi
fi

# ---------------------------------------------------------------- summary
echo "-----------------------"
if [ "$FAIL" -gt 0 ]; then
    echo "Summary: $PASS passed, $FAIL failed"
    exit 1
fi

echo "Summary: $PASS passed, 0 failed"
echo "Note: this is a lab smoke test, not a production acceptance suite."
