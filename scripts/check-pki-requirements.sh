#!/usr/bin/env bash
#
# PQC PKI readiness checker (upstream Dogtag workaround)
#
# Run inside the RHEL-10.2-PKI distro as root:
#   bash scripts/check-pki-requirements.sh
#
# To require FIPS mode:
#   REQUIRE_FIPS=1 bash scripts/check-pki-requirements.sh
#
# Exit codes: 0 = no hard failures, 1 = one or more hard failures, 2 = usage error.

set -u

PASS=0
WARN=0
FAIL=0

ok()   { printf '[ PASS ] %s\n' "$*"; PASS=$((PASS + 1)); }
warn() { printf '[ WARN ] %s\n' "$*"; WARN=$((WARN + 1)); }
bad()  { printf '[ FAIL ] %s\n' "$*"; FAIL=$((FAIL + 1)); }
info() { printf '[ INFO ] %s\n' "$*"; }

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this script as root." >&2
    exit 2
fi

FQDN=${FQDN:-pqc-pki.redhat.consulting}
CA_INSTANCE=${CA_INSTANCE:-pqc-pki-CA}
CA_SIGNING_CERT=${CA_SIGNING_CERT:-/root/pki/ca_signing.crt}

echo "PQC PKI readiness check (upstream Dogtag)"
echo "----------------------------"

# ---------------------------------------------------------------- platform
if grep -qi microsoft /proc/version 2>/dev/null; then
    info "WSL detected: $(grep -io 'microsoft[^ ]*' /proc/version | head -n1)"
    warn "RHEL on WSL is for development/learning only; not production"
fi

os_version=$(source /etc/os-release 2>/dev/null; printf '%s' "${VERSION_ID:-}")
if [ -n "$os_version" ] && [ "${os_version%%.*}" -ge 10 ] 2>/dev/null; then
    ok "RHEL ${os_version} or later detected"
else
    bad "RHEL 10 or later required (found ${os_version:-unknown})"
fi

if [ "$(ps -p 1 -o comm= 2>/dev/null)" = "systemd" ]; then
    ok "systemd is running"
else
    bad "systemd is not PID 1"
fi

resolved=$(getent hosts "$FQDN" 2>/dev/null | awk '{print $1; exit}')
if [ -n "$resolved" ]; then
    ok "FQDN resolves: $FQDN -> $resolved"
else
    bad "FQDN does not resolve: $FQDN"
fi

selinux=$(getenforce 2>/dev/null || echo Disabled)
if [ "$selinux" = "Enforcing" ]; then
    ok "SELinux is Enforcing"
else
    warn "SELinux is '$selinux'; accepted as a WSL lab limitation"
fi

if [ "${REQUIRE_FIPS:-0}" = "1" ]; then
    if [ "$(cat /proc/sys/crypto/fips_enabled 2>/dev/null || echo 0)" = "1" ]; then
        ok "FIPS mode is enabled"
    else
        bad "FIPS mode is required but unavailable"
    fi
else
    info "FIPS check skipped (set REQUIRE_FIPS=1 to enforce it)"
fi

# ---------------------------------------------------------------- packages
if rpm -q idm-pki-ca >/dev/null 2>&1; then
    pki_version=$(rpm -q --qf '%{VERSION}' idm-pki-ca)
    ok "Dogtag PKI $pki_version is installed (upstream, not RHCS)"
    if command -v pki >/dev/null 2>&1; then
        info "pki CLI: $(pki --version 2>/dev/null | head -n1)"
    fi
else
    bad "idm-pki-ca is not installed"
fi

if rpm -q 389-ds-base >/dev/null 2>&1; then
    ds_version=$(rpm -q --qf '%{VERSION}' 389-ds-base)
    ok "389-ds-base $ds_version is installed (upstream, not RHDS)"
else
    bad "389-ds-base is not installed"
fi

if command -v openssl >/dev/null 2>&1; then
    if openssl list -signature-algorithms 2>/dev/null | grep -q 'ML-DSA-65'; then
        ok "OpenSSL supports ML-DSA-65"
    else
        bad "OpenSSL does not support ML-DSA-65"
    fi
    if openssl list -kem-algorithms 2>/dev/null | grep -q 'ML-KEM-768'; then
        ok "OpenSSL supports ML-KEM-768"
    else
        bad "OpenSSL does not support ML-KEM-768"
    fi
fi

# ---------------------------------------------------------------- services
if command -v dsctl >/dev/null 2>&1; then
    if dsctl localhost status 2>/dev/null | grep -q 'is running'; then
        ok "Directory Server instance 'localhost' is running"
    else
        warn "Directory Server instance 'localhost' is not running (or not created)"
    fi
fi

if command -v pki-server >/dev/null 2>&1; then
    if pki-server status "$CA_INSTANCE" 2>/dev/null | grep -q 'Active: True'; then
        ok "CA instance '$CA_INSTANCE' is active"
    else
        warn "CA instance '$CA_INSTANCE' is not active (or not created)"
    fi
fi

if command -v systemctl >/dev/null 2>&1; then
    if [ "$(systemctl is-enabled pki-tomcatd.target 2>/dev/null)" = "enabled" ]; then
        ok "pki-tomcatd.target is enabled for boot"
    else
        warn "pki-tomcatd.target is not enabled for boot"
    fi
fi

if [ -s "$CA_SIGNING_CERT" ]; then
    if openssl x509 -in "$CA_SIGNING_CERT" -noout -text 2>/dev/null \
        | grep -q 'Public Key Algorithm: ML-DSA-65'; then
        ok "CA signing certificate is ML-DSA-65"
    else
        warn "CA signing certificate is not ML-DSA-65"
    fi
    if openssl x509 -in "$CA_SIGNING_CERT" -noout -subject 2>/dev/null \
        | grep -q 'CN=redhat.consulting Lab PQC Root CA'; then
        ok "CA signing subject is CN=redhat.consulting Lab PQC Root CA"
    else
        warn "CA signing subject does not match the expected PQC root"
    fi
else
    warn "CA signing certificate not found: $CA_SIGNING_CERT"
fi

# ---------------------------------------------------------------- network
for port in 636 8443 8080; do
    if ss -ltn 2>/dev/null | awk '{print $4}' | grep -q ":${port}$"; then
        ok "Port ${port} is listening"
    else
        warn "Port ${port} is not listening"
    fi
done

if command -v firewall-cmd >/dev/null 2>&1; then
    if firewall-cmd --state >/dev/null 2>&1; then
        ok "firewalld is active"
    else
        warn "firewalld is installed but not active"
    fi
else
    warn "firewalld is not installed (accepted for this offline WSL lab)"
fi

if command -v chronyc >/dev/null 2>&1; then
    if chronyc tracking >/dev/null 2>&1; then
        ok "chronyd is synchronizing"
    else
        warn "chronyd is installed but not synchronizing"
    fi
else
    warn "chrony is not installed (WSL follows the Windows clock)"
fi

# ---------------------------------------------------------------- resources
mem_kb=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
mem_gib=$((mem_kb / 1024 / 1024))
if [ "$mem_gib" -ge 5 ]; then
    ok "Memory: ${mem_gib} GiB assigned"
else
    warn "Memory: ${mem_gib} GiB assigned; 5 GiB or more is recommended"
fi

disk_gib=$(df -Pk / | awk 'NR==2 {print int($4 / 1024 / 1024)}')
if [ "$disk_gib" -ge 20 ]; then
    ok "Free space on /: ${disk_gib} GiB"
else
    warn "Free space on /: ${disk_gib} GiB; 20 GiB or more is recommended"
fi

# ---------------------------------------------------------------- summary
echo "----------------------------"
echo "Summary: ${PASS} passed, ${WARN} warnings, ${FAIL} failed"
if [ "$FAIL" -gt 0 ]; then
    echo "Result: NOT READY — resolve the FAIL items before deploying."
    exit 1
fi

echo "Result: no hard requirement failures detected."
if [ "$selinux" != "Enforcing" ]; then
    echo "Lab mode: SELinux is not enforcing; do not use this host for production."
fi
echo "Review warnings and the WSL platform limitations in docs/deployment-plan.md."
