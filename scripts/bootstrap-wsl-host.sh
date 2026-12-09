#!/usr/bin/env bash
# Phase 0 host baseline for the PQC lab (upstream Dogtag workaround).
# Run as root inside the WSL distro RHEL-10.2-PKI.
set -euo pipefail

hostname_short="pqc-pki"
fqdn="pqc-pki.redhat.consulting"
lab_user="pkiadmin"

getent group wheel >/dev/null || groupadd wheel

if ! id "$lab_user" >/dev/null 2>&1; then
    useradd -m -G wheel -s /bin/bash "$lab_user"
    echo "created user $lab_user"
else
    echo "user $lab_user already exists"
fi

# Set a random initial password once; change it after first login.
password_file="/root/${lab_user}-initial-password"
if [ ! -s "$password_file" ]; then
    pw="$(openssl rand -base64 18)"
    echo "${lab_user}:${pw}" | chpasswd
    printf '%s\n' "$pw" > "$password_file"
    chmod 600 "$password_file"
    echo "initial $lab_user password stored in $password_file"
else
    echo "initial $lab_user password already recorded"
fi

cat >/etc/wsl.conf <<EOF
[boot]
systemd=true

[network]
hostname=${hostname_short}
generateHosts=false

[user]
default=${lab_user}
EOF

cat >/etc/hosts <<EOF
127.0.0.1   localhost
127.0.1.1   ${fqdn} ${hostname_short}
::1         localhost ip6-localhost ip6-loopback
EOF

echo "host baseline applied: hostname=${hostname_short}, fqdn=${fqdn}"
