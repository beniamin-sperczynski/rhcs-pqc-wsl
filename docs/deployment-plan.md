# PQC PKI on WSL 2 — Deployment Plan (RHCS Workaround)

| Item | Value |
|---|---|
| Target WSL distro | `RHEL-10.2-PKI` |
| Operating system | Red Hat Enterprise Linux 10.2 (Coughlan) |
| FQDN | `pqc-pki.redhat.consulting` |
| Product | Dogtag PKI 11.9.0 (upstream; not RHCS) |
| Directory service | `389-ds-base` 3.2.0 (upstream; not RHDS) |
| Topology | Single-node lab: 389-ds + ML-DSA root CA |
| Security domain | `PQC-PKI-REDHAT-CONSULTING` |
| Plan date | 2026-12-08 |
| Status | **Deployed and verified**; this document is the reusable procedure |

> [!WARNING]
> **Support boundary.** RHEL on WSL is supported for development and learning,
> not production. An RHCS/RHDS subscription or trial was not available, so the
> lab uses the alternate upstream packages `idm-pki-*` 11.9.0 and
> `389-ds-base` 3.2.0 from RHEL 10 AppStream. These are not Red Hat
> Certificate System or Red Hat Directory Server and are not Red Hat-supported.
> WSL cannot enforce SELinux or provide FIPS mode. Hybrid ML-KEM is not
> FIPS-approved. This is a lab/PoC deployment.

> [!NOTE]
> **Terminology.** “RHCS” in this plan identifies the project/requirement and
> the unavailable Red Hat product. The deployed CA is a **Dogtag CA**, and the
> deployed directory is **389-ds-base**. “RHCS/RHDS entitlement” refers to the
> missing official subscription, not to the deployed software.

---

## 1. Goal and scope

Deploy a single-node, PQC-ready PKI lab with:

- One Dogtag CA whose signing key, TLS certificate, admin certificate, and
  issued server certificates use **ML-DSA-65**.
- One 389-ds instance holding the CA backend and the security domain.
- ML-DSA-65 server certificates for:
  - `api.demo.redhat.consulting`
  - `*.apps.demo.redhat.consulting`
  - `pqc-poc.apps.demo.redhat.consulting`
- ML-KEM-768 experimental certificates for the same names, issued by a
  separate ML-DSA CA because Dogtag 11.9 has no ML-KEM enrollment profile.
- TLS 1.3 verification with `mldsa65` authentication and
  `X25519MLKEM768` key exchange.
- Repeatable evidence and encrypted backup.

Out of scope: public trust, production support, OCSP/ACME/EST/KRA,
multi-node replication, FIPS validation, and browser compatibility testing
for ML-DSA.

## 2. Naming and topology

| Item | Value |
|---|---|
| WSL distro | `RHEL-10.2-PKI` |
| WSL user | `pkiadmin` |
| Short hostname | `pqc-pki` |
| FQDN | `pqc-pki.redhat.consulting` |
| Directory Server instance | `localhost` |
| Directory suffix | `dc=redhat,dc=consulting` |
| CA backend | `pqc-pki-ca` |
| CA suffix | `dc=pqc-pki,dc=redhat,dc=consulting` |
| CA instance | `pqc-pki-CA` |
| Security domain | `PQC-PKI-REDHAT-CONSULTING` |
| CA signing subject | `CN=redhat.consulting Lab PQC Root CA` |
| ML-KEM CA subject | `CN=redhat.consulting Lab ML-KEM Root CA` |
| CA config/secrets | `/root/pki` |
| ML-KEM artifacts | `/root/pki/pqc-kem` |
| Backup | `/root/pki-backup-YYYY-MM-DD.tar.gz.gpg` |

```text
+--------------------------------------------------------------+
| RHEL-10.2-PKI (WSL 2)                                        |
|                                                              |
|  Directory Server localhost :389/:636                        |
|    dc=redhat,dc=consulting                                    |
|    dc=pqc-pki,dc=redhat,dc=consulting                         |
|    o=pqc-pki-ca-ca                                            |
|                                                              |
|  Dogtag CA pqc-pki-CA :8443/:8080                             |
|    signing key: ML-DSA-65                                     |
|    TLS cert:    ML-DSA-65                                     |
|                                                              |
|  OpenSSL ML-DSA KEM CA                                        |
|    ML-KEM-768 certificates (KEM-only)                         |
+--------------------------------------------------------------+
```

DNS uses hosts files or split-horizon DNS. Do not publish a public A record
pointing at `127.0.0.1`. For the lab:

```text
Windows: 127.0.0.1 pqc-pki.redhat.consulting pqc-pki
WSL:     127.0.1.1 pqc-pki.redhat.consulting pqc-pki
```

## 3. Prerequisites

- RHEL 10.2 WSL image (`rhel-10.2-x86_64-wsl2.wsl`).
- RHEL 10 AppStream RPMs for `idm-pki-*` 11.9 and `389-ds-base` 3.2.
- OpenSSL 3.5+ with ML-DSA and ML-KEM support.
- Root access in the WSL distro.
- Ports 389, 636, 8080, 8443 available.

Check the crypto stack:

```bash
openssl version
openssl list -signature-algorithms | grep ML-DSA-65
openssl list -kem-algorithms | grep ML-KEM-768
```

Expected: OpenSSL 3.5.8 or later, with ML-DSA-65 and ML-KEM-768 listed.

## 4. Phase 0 — Import a fresh WSL distro

Do not clone the previous lab. Import the clean RHEL 10.2 image:

```powershell
wsl.exe --import RHEL-10.2-PKI `
  C:\Users\admin\WSL\RHEL-10.2-PKI `
  C:\Users\admin\Downloads\rhel-10.2-x86_64-wsl2.wsl `
  --version 2
```

Inside the new distro:

```bash
useradd -m -G wheel pkiadmin
passwd pkiadmin
echo 'pkiadmin ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/pkiadmin
chmod 440 /etc/sudoers.d/pkiadmin

cat >/etc/wsl.conf <<'EOF'
[boot]
systemd=true

[network]
hostname=pqc-pki
generateHosts=false

[user]
default=pkiadmin
EOF

cat >/etc/hosts <<'EOF'
127.0.0.1   localhost
127.0.1.1   pqc-pki.redhat.consulting pqc-pki
::1         localhost ip6-localhost ip6-loopback
EOF

wsl.exe --terminate RHEL-10.2-PKI
```

Verify:

```bash
hostname -f
getent hosts pqc-pki.redhat.consulting
```

**Gate G0:** `hostname -f` returns `pqc-pki.redhat.consulting` and the hostname
resolves inside WSL.

## 5. Phase 1 — Packages and host baseline

Configure the offline repository:

```bash
cat >/etc/yum.repos.d/pki-offline.repo <<'EOF'
[pki-offline]
name=PKI offline lab
baseurl=file:///mnt/c/Users/admin/pki-offline
enabled=1
gpgcheck=0
EOF

dnf -y install idm-pki-ca idm-pki-server idm-pki-tools \
  389-ds-base python3-lib389
```

Verify:

```bash
rpm -q idm-pki-ca idm-pki-server idm-pki-tools 389-ds-base python3-lib389
pki --version
```

Expected: `idm-pki` 11.9.0, `389-ds-base` 3.2.0, `pki` 11.9.0.

**Gate G1:** the packages are installed and `pki --version` reports 11.9.0.

## 6. Phase 2 — 389-ds

Create the deployment directory and Directory Manager password file:

```bash
mkdir -p /root/pki
chmod 700 /root/pki
openssl rand -base64 24 | tr -d '\n' > /root/pki/dm-password
chmod 600 /root/pki/dm-password
```

Create `/root/ds.inf`:

```text
[general]
full_machine_name = pqc-pki.redhat.consulting
start = True
strict_host_checking = False

[slapd]
instance_name = localhost
port = 389
secure_port = 636
root_password = <DM_PASSWORD>
self_sign_cert = True
self_sign_cert_valid_months = 12

[backend-userroot]
suffix = dc=redhat,dc=consulting
create_suffix_entry = True
```

Install, export the bootstrap CA, and create the CA suffix:

```bash
mkdir -p /root/pki
chmod 700 /root/pki
dscreate from-file /root/ds.inf
dsctl localhost status

dsconf localhost backend create \
  --suffix "dc=pqc-pki,dc=redhat,dc=consulting" \
  --be-name pqc-pki-ca

certutil -L -d /etc/dirsrv/slapd-localhost \
  -n "Self-Signed-CA" -a > /root/pki/ds_ca.pem
chmod 644 /root/pki/ds_ca.pem

ldapadd -x -H ldaps://pqc-pki.redhat.consulting:636 \
  -o tls_cacert=/root/pki/ds_ca.pem \
  -D "cn=Directory Manager" -y /root/pki/dm-password <<'EOF'
dn: dc=pqc-pki,dc=redhat,dc=consulting
objectClass: top
objectClass: domain
dc: pqc-pki
EOF

ldapsearch -x -H ldaps://pqc-pki.redhat.consulting:636 \
  -o tls_cacert=/root/pki/ds_ca.pem \
  -y /root/pki/dm-password \
  -b dc=redhat,dc=consulting -s base dn
```

**Gate G2:** the DS is running, both suffixes exist, and LDAPS searches return
`result: 0 Success`.

## 7. Phase 3 — Dogtag ML-DSA CA

Generate fresh secrets and store them under `/root/pki` (`dm-password`,
`client-db-password`, `pkcs12-password`, `security-domain-password`,
`admin-password`). The `ca.cfg` file contains these values in plain text, so
keep it mode `0600`.

Create `/root/pki/ca.cfg` with the new values. The critical settings are:

```ini
[DEFAULT]
pki_instance_name=pqc-pki-CA
pki_hostname=pqc-pki.redhat.consulting
pki_https_port=8443
pki_http_port=8080

pki_admin_key_type=mldsa
pki_admin_key_size=65
pki_admin_key_algorithm=ML-DSA-65

pki_client_dir=/root/pki/pqc-pki-CA
pki_client_database_dir=/root/pki/pqc-pki-CA/certs_db
pki_client_database_password=<CLIENT_DB_PASSWORD>
pki_client_admin_cert_p12=/root/pki/pqc-pki-CA/ca_admin_cert.p12
pki_client_pkcs12_password=<PKCS12_PASSWORD>

pki_ds_hostname=pqc-pki.redhat.consulting
pki_ds_bind_dn=cn=Directory Manager
pki_ds_ldaps_port=636
pki_ds_password=<DM_PASSWORD>
pki_ds_secure_connection=True
pki_ds_secure_connection_ca_pem_file=/root/pki/ds_ca.pem
pki_ds_remove_data=True
pki_ds_database=pqc-pki-ca
pki_ds_base_dn=dc=pqc-pki,dc=redhat,dc=consulting

pki_security_domain_hostname=pqc-pki.redhat.consulting
pki_security_domain_name=PQC-PKI-REDHAT-CONSULTING
pki_security_domain_https_port=8443
pki_security_domain_password=<SECURITY_DOMAIN_PASSWORD>

[Tomcat]
pki_ajp_port=8009
pki_tomcat_server_port=8005

[CA]
pki_import_admin_cert=False

pki_ca_signing_key_type=mldsa
pki_ca_signing_key_size=65
pki_ca_signing_key_algorithm=ML-DSA-65
pki_ca_signing_signing_algorithm=ML-DSA-65
pki_ca_signing_subject_dn=CN=redhat.consulting Lab PQC Root CA

pki_ocsp_signing_key_type=mldsa
pki_ocsp_signing_key_size=65
pki_ocsp_signing_key_algorithm=ML-DSA-65
pki_ocsp_signing_signing_algorithm=ML-DSA-65

pki_audit_signing_key_type=mldsa
pki_audit_signing_key_size=65
pki_audit_signing_key_algorithm=ML-DSA-65
pki_audit_signing_signing_algorithm=ML-DSA-65

pki_subsystem_key_type=mldsa
pki_subsystem_key_size=65
pki_subsystem_key_algorithm=ML-DSA-65

pki_sslserver_key_type=mldsa
pki_sslserver_key_size=65
pki_sslserver_key_algorithm=ML-DSA-65

pki_admin_email=caadmin@pqc-pki.redhat.consulting
pki_admin_name=caadmin
pki_admin_nickname=caadmin
pki_admin_password=<ADMIN_PASSWORD>
pki_admin_uid=caadmin
```

Deploy:

```bash
chmod 600 /root/pki/ca.cfg
pkispawn --precheck -s CA -f /root/pki/ca.cfg
pkispawn -s CA -f /root/pki/ca.cfg --debug
```

Enable boot:

```bash
systemctl enable pki-tomcatd.target \
  pki-tomcatd@pqc-pki-CA.service
systemctl start pki-tomcatd.target
```

Export trust and verify:

```bash
pki-server cert-export ca_signing \
  --cert-file /root/pki/ca_signing.crt \
  -i pqc-pki-CA

pki -d /root/pki/pqc-pki-CA/certs_db \
  -C /root/pki/client-db-password \
  nss-cert-import --cert /root/pki/ca_signing.crt \
  --trust CT,C,C ca_signing

pki -d /root/pki/pqc-pki-CA/certs_db \
  -C /root/pki/client-db-password \
  -n caadmin -U https://pqc-pki.redhat.consulting:8443 \
  ca-user-show caadmin

pki -d /root/pki/pqc-pki-CA/certs_db \
  -C /root/pki/client-db-password \
  -n caadmin -U https://pqc-pki.redhat.consulting:8443 \
  securitydomain-show
```

Check the CA signing certificate:

```bash
openssl x509 -in /root/pki/ca_signing.crt -noout \
  -subject -issuer -dates

openssl x509 -in /root/pki/ca_signing.crt -noout -text \
  | grep -E 'Public Key Algorithm|Signature Algorithm'
```

Expected:

```text
subject=CN=redhat.consulting Lab PQC Root CA
issuer=CN=redhat.consulting Lab PQC Root CA
Public Key Algorithm: ML-DSA-65
Signature Algorithm: ML-DSA-65
```

**Gate G3:** the CA is active, the CA signing certificate is ML-DSA-65, the
admin CLI works, and the security domain is visible.

## 8. Phase 4 — Issue ML-DSA server certificates

The Dogtag CA includes the `caMLDSAServerCert` profile. For each domain, generate
an ML-DSA-65 CSR and submit it:

```bash
DOMAIN=api.demo.redhat.consulting
openssl genpkey -algorithm ML-DSA-65 -out "/root/pki/$DOMAIN.key"
openssl req -new -key "/root/pki/$DOMAIN.key" \
  -out "/root/pki/$DOMAIN.csr" \
  -subj "/CN=$DOMAIN" \
  -addext "subjectAltName=DNS:$DOMAIN"

PKI=(pki -d /root/pki/pqc-pki-CA/certs_db \
  -C /root/pki/client-db-password \
  -n caadmin -U https://pqc-pki.redhat.consulting:8443)

"${PKI[@]}" ca-cert-request-submit \
  --profile caMLDSAServerCert \
  --csr-file "/root/pki/$DOMAIN.csr"
```

Approve and export:

```bash
"${PKI[@]}" ca-cert-request-approve <REQUEST_ID> --force
"${PKI[@]}" ca-cert-export <CERT_ID> --output-file "/root/pki/$DOMAIN.crt"
```

Repeat for `*.apps.demo.redhat.consulting` and
`pqc-poc.apps.demo.redhat.consulting`. Verify each certificate:

```bash
openssl verify -CAfile /root/pki/ca_signing.crt \
  -purpose sslserver -verify_hostname "$DOMAIN" \
  "/root/pki/$DOMAIN.crt"
```

TLS 1.3 test:

```bash
openssl s_server -accept 19443 \
  -cert "/root/pki/$DOMAIN.crt" \
  -key "/root/pki/$DOMAIN.key" \
  -www -tls1_3 -groups X25519MLKEM768 &

openssl s_client -connect 127.0.0.1:19443 -tls1_3 \
  -CAfile /root/pki/ca_signing.crt \
  -verify_hostname "$DOMAIN" -servername "$DOMAIN" \
  -sigalgs mldsa65 -groups X25519MLKEM768 -brief
```

Expected:

```text
Signature type: mldsa65
Verification: OK
Negotiated TLS1.3 group: X25519MLKEM768
```

**Gate G4:** all three ML-DSA certificates verify and complete a TLS 1.3
handshake with `mldsa65` and `X25519MLKEM768`.

## 9. Phase 5 — ML-KEM certificates

Dogtag 11.9 does not provide an ML-KEM profile. Use the separate ML-DSA CA
workflow in [pqc/README.md](../pqc/README.md):

```bash
bash pqc/generate-kem-certs.sh
```

This creates:

```text
/root/pki/pqc-kem/ca/kem-root-ca.crt
/root/pki/pqc-kem/leaves/<domain>.crt|key|pub
/root/pki/pqc-kem/bundles/<domain>-mlkem-chain.pem
```

The ML-KEM CA subject is:

```text
CN=redhat.consulting Lab ML-KEM Root CA
```

Verify KEM operation with the public key extracted from each certificate:

```bash
openssl x509 -in <cert> -pubkey -noout > /tmp/pub.pem
openssl pkeyutl -encap -inkey /tmp/pub.pem -pubin \
  -out /tmp/ct.bin -secret /tmp/s1.bin
openssl pkeyutl -decap -inkey <key> -in /tmp/ct.bin \
  -secret /tmp/s2.bin
cmp /tmp/s1.bin /tmp/s2.bin
```

ML-KEM certificates must be rejected as TLS server certificates:

```bash
openssl s_server -accept 19444 -cert <mlkem.crt> -key <mlkem.key> -www -tls1_3
# error setting certificate ... unknown certificate type
```

**Gate G5:** all three ML-KEM certificates verify, KEM operations match, and
TLS server use is correctly rejected.

## 10. Phase 6 — Verification, evidence, and backup

Run the smoke test and requirements checker:

```bash
bash scripts/check-pki-requirements.sh
bash scripts/smoke-test-pki.sh
```

Run the full evidence suite:

```bash
bash pqc/verify-deployment.sh
```

The evidence report is written under `pqc/evidence/<timestamp>/REPORT.md`.
Expected result: **36 passed, 0 failed**.

Restart test:

```powershell
wsl.exe --terminate RHEL-10.2-PKI
wsl.exe -d RHEL-10.2-PKI -u root -e bash -lc \
  "systemctl is-system-running --wait; dsctl localhost status; pki-server status pqc-pki-CA; curl -sk https://pqc-pki.redhat.consulting:8443/ca/admin/ca/getStatus"
```

Expected: DS running, CA active, status `running`.

Create the encrypted backup:

```bash
tar -czf - \
  /var/lib/pki/pqc-pki-CA \
  /etc/sysconfig/pki/tomcat/pqc-pki-CA \
  /var/lib/dirsrv/slapd-localhost \
  /etc/dirsrv/slapd-localhost \
  /root/pki \
  /root/ds.inf \
  | gpg --batch --yes --pinentry-mode loopback \
      --passphrase-file /root/pki/backup-passphrase \
      --symmetric --cipher-algo AES256 \
      -o /root/pki-backup-$(date +%F).tar.gz.gpg
```

**Gate G6:** evidence reports 36/0, services return after restart, and the
backup decrypts and lists.

## 11. Gates

| Gate | Pass criterion | Stop if |
|---|---|---|
| G0 | Fresh distro boots, FQDN resolves | Hostname/hosts cannot be fixed |
| G1 | Packages and OpenSSL/NSS PQC support present | Packages or crypto support missing |
| G2 | 389-ds running; new suffixes exist; LDAPS search succeeds | Suffix/TLS failure |
| G3 | ML-DSA CA active; signing cert ML-DSA-65; admin CLI works | `pkispawn` or admin authentication fails |
| G4 | ML-DSA leaves verify and complete TLS 1.3 | Profile or TLS handshake failure |
| G5 | ML-KEM certs verify; KEM operations match; TLS server use rejected | KEM/CA failure |
| G6 | Evidence 36/0; restart and backup pass | Any failed check |

## 12. Risks and limitations

| Risk | Severity | Impact | Mitigation |
|---|---|---|---|
| WSL not supported for production | High | No production support | Use a RHEL 10.2 VM on a certified hypervisor for production |
| SELinux disabled | High | Cannot meet the official RHCS host security baseline | Lab only; do not promote |
| FIPS unavailable | High (if required) | Cannot validate FIPS 140-3 | Separate VM with FIPS enabled at install |
| Upstream packages unbranded | High | No Red Hat support | Lab only; obtain RHCS/RHDS entitlements for production |
| ML-KEM not supported by Dogtag profiles | Medium | Separate KEM CA required | Keep the split-CA design; document issuer distinction |
| Browser ML-DSA support | Medium | Browser UI may fail | Use `pki` CLI/OpenSSL; test browsers early |
| Directory Server bootstrap certificate expires 2027-12-08 | Medium | CA loses LDAPS | Replace the Directory Server certificate with a CA-issued one |
| `firewalld`/`chrony` absent | Low | No host firewall/NTP baseline | Install from RHEL AppStream or offline cache |
| ML-KEM leaves expire 2027-03-08 | Medium | KEM test certs expire | Rotate with `generate-kem-certs.sh` |

## 13. Acceptance checklist

- [x] Fresh `RHEL-10.2-PKI` distro imported and configured.
- [x] `hostname -f` returns `pqc-pki.redhat.consulting`.
- [x] `idm-pki-*` 11.9.0 and `389-ds-base` 3.2.0 installed.
- [x] 389-ds `localhost` running with `dc=redhat,dc=consulting` and the CA suffix.
- [x] LDAPS searches succeed against both suffixes.
- [x] Dogtag CA `pqc-pki-CA` active with an ML-DSA-65 signing key.
- [x] CA signing subject is `CN=redhat.consulting Lab PQC Root CA`.
- [x] Tomcat SSL certificate is ML-DSA-65 with SAN `pqc-pki.redhat.consulting`.
- [x] Admin CLI and security domain work with an ML-DSA admin certificate.
- [x] ML-DSA server certificates issued for all three names via `caMLDSAServerCert`.
- [x] ML-DSA TLS 1.3 handshakes use `mldsa65` and `X25519MLKEM768`.
- [x] ML-KEM-768 certificates issued by the separate ML-DSA CA.
- [x] ML-KEM KEM operations pass and TLS server use is rejected.
- [x] Evidence suite reports 36 passed, 0 failed.
- [x] Services return after `wsl --terminate`.
- [x] Encrypted backup created and verified.
- [ ] Directory Server bootstrap certificate replaced before 2027-12-08.
- [ ] Browser UI compatibility tested.
- [ ] `firewalld`/`chrony` baseline added.

## 14. References

- [Deployment record](deployment-record.md)
- [PQC certificate workflow](../pqc/README.md)
- [Latest evidence](../pqc/evidence/20261208T191019Z/REPORT.md)
- [Requirements checker](../scripts/check-pki-requirements.sh)
- [Smoke test](../scripts/smoke-test-pki.sh)
- [Dogtag PKI documentation](https://www.dogtagpki.org/)
- [389 Directory Server documentation](https://www.port389.org/)

## Appendix A — Files

| File | Purpose |
|---|---|
| `deploy/wsl.conf.example` | WSL hostname, systemd, and default user |
| `deploy/ds.inf.example` | 389-ds `dscreate` values for the new suffix |
| `deploy/ca-mldsa.cfg.example` | Dogtag ML-DSA CA `pkispawn` configuration |
| `pqc/generate-kem-certs.sh` | ML-KEM CA and certificate generation |
| `pqc/verify-deployment.sh` | Full evidence suite |
| `scripts/check-pki-requirements.sh` | Host/package/service readiness checks |
| `scripts/smoke-test-pki.sh` | Functional CA/DS smoke test |
| `pqc/evidence/20261208T191019Z/` | Latest proof set |
