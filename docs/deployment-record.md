# RHCS PQC PKI — Deployment Record (Upstream Dogtag Workaround)

| Item | Value |
|---|---|
| Deployment date | 2026-12-08 |
| Host | WSL 2 distro `RHEL-10.2-PKI` |
| OS | Red Hat Enterprise Linux 10.2 (Coughlan) |
| FQDN | `pqc-pki.redhat.consulting` |
| CA | Dogtag PKI 11.9.0 (`idm-pki-*`) |
| CA instance | `pqc-pki-CA` |
| Security domain | `PQC-PKI-REDHAT-CONSULTING` |
| Directory Server | `389-ds-base` 3.2.0, instance `localhost` |
| Directory suffix | `dc=redhat,dc=consulting` |
| CA suffix | `dc=pqc-pki,dc=redhat,dc=consulting` |
| CA signing subject | `CN=redhat.consulting Lab PQC Root CA` |
| CA signing algorithm | **ML-DSA-65** |
| CA URL | <https://pqc-pki.redhat.consulting:8443/ca/> |
| Status | **Deployed and verified as a lab/PoC** |

> [!WARNING]
> This is an alternate upstream PKI, not Red Hat Certificate System or Red Hat
> Directory Server. An RHCS/RHDS subscription or trial was not available, so
> the lab uses `idm-pki-*` 11.9.0 and `389-ds-base` 3.2.0 from RHEL 10
> AppStream. These packages are unbranded and not Red Hat-supported. WSL
> cannot provide SELinux Enforcing, FIPS mode, or a certified hypervisor.

> [!NOTE]
> **Terminology.** In this document, “RHCS” identifies the project/requirement
> and the unavailable Red Hat product. The deployed CA is a **Dogtag CA**, and
> the deployed directory is **389-ds-base**. References to “RHCS/RHDS
> entitlement” describe the missing official subscription; they do not claim
> that the deployed software is branded RHCS/RHDS.

## 1. Architecture

The deployment uses two certificate authorities for two different purposes:

| CA | Key / signature | Subject | Purpose |
|---|---|---|---|
| Dogtag CA | ML-DSA-65 / ML-DSA-65 | `CN=redhat.consulting Lab PQC Root CA` | Root of the lab PKI, admin authentication, ML-DSA server certificates |
| ML-KEM CA | ML-DSA-65 / ML-DSA-65 | `CN=redhat.consulting Lab ML-KEM Root CA` | Experimental ML-KEM-768 certificates |

The Dogtag CA is the primary PQC root. It uses an ML-DSA-65 signing key and the
official Dogtag `caMLDSAServerCert` enrollment profile. Dogtag 11.9 provides
ML-DSA profiles but no ML-KEM profile, so ML-KEM certificates are issued by a
separate OpenSSL ML-DSA CA.

TLS 1.3 uses ML-DSA for certificate authentication and hybrid
`X25519MLKEM768` for key exchange. ML-KEM certificates are KEM-only; they
cannot sign a TLS `CertificateVerify`.

## 2. Package source

The account has no RHCS/RHDS entitlement. The following packages were
installed offline from the staged RHEL 10 AppStream RPMs:

| Package | Version |
|---|---|
| `idm-pki-ca` | 11.9.0-6.el10_2.1 |
| `idm-pki-server` | 11.9.0-6.el10_2.1 |
| `idm-pki-tools` | 11.9.0-6.el10_2.1 |
| `389-ds-base` | 3.2.0-12.el10_2 |
| `python3-lib389` | 3.2.0-12.el10_2 |

Runtime crypto versions:

```text
OpenSSL 3.5.8
NSS 3.124.0
PKI Command-Line Interface 11.9.0
```

The offline RPM repository is `C:\Users\admin\pki-offline`, configured inside
the distro as `/etc/yum.repos.d/pki-offline.repo` with
`baseurl=file:///mnt/c/Users/admin/pki-offline`.

## 3. Directory Server

- Instance: `localhost` (`slapd-localhost`).
- LDAP 389 and LDAPS 636.
- Suffix: `dc=redhat,dc=consulting`.
- CA backend: `pqc-pki-ca`, suffix
  `dc=pqc-pki,dc=redhat,dc=consulting`.
- CA internal suffix created by `pkispawn`: `o=pqc-pki-ca-ca`.
- Bootstrap TLS certificate: 389-ds self-signed, valid
  2026-12-08 to **2027-12-08**.
- Trust export: `/root/pki/ds_ca.pem`.
- LDAPS searches against both suffixes succeed with
  `/root/pki/dm-password`.

## 4. Dogtag CA

- Instance: `pqc-pki-CA`.
- Systemd unit: `pki-tomcatd@pqc-pki-CA.service`.
- HTTPS 8443, HTTP 8080, Tomcat shutdown 8005, AJP 8009.
- CA signing certificate:

```text
subject=CN=redhat.consulting Lab PQC Root CA
issuer=CN=redhat.consulting Lab PQC Root CA
serial=01F3BDE4DBF13185DDD6918F0A41BD4A
notBefore=2026-12-08 19:01:06 UTC
notAfter=2046-12-08 19:01:06 UTC
Public Key Algorithm: ML-DSA-65
Signature Algorithm: ML-DSA-65
```

- Tomcat SSL certificate:

```text
subject=O=PQC-PKI-REDHAT-CONSULTING, OU=pqc-pki-CA,
        CN=pqc-pki.redhat.consulting
issuer=CN=redhat.consulting Lab PQC Root CA
serial=BCF83AC96935BC01FDB0F2FCD82C6DBC
notAfter=2028-11-27 19:01:39 UTC
Public Key Algorithm: ML-DSA-65
Signature Algorithm: ML-DSA-65
```

- Bootstrap administrator: `caadmin`, ML-DSA-65 certificate.
- Client NSS DB: `/root/pki/pqc-pki-CA/certs_db`.
- Client DB password: `/root/pki/client-db-password`.
- Admin PKCS#12: `/root/pki/pqc-pki-CA/ca_admin_cert.p12`.
- Security domain: `PQC-PKI-REDHAT-CONSULTING`, domain manager CA.
- `pki-tomcatd.target` and the instance unit are enabled for boot.

## 5. Certificates issued

### ML-DSA server certificates from the Dogtag CA

Profile: `caMLDSAServerCert`.

| Domain | Serial | Issuer | Not after |
|---|---|---|---|
| `api.demo.redhat.consulting` | `0D1FC97358CE60175F51FFE8EF2699B7` | `CN=redhat.consulting Lab PQC Root CA` | 2028-11-27 |
| `*.apps.demo.redhat.consulting` | `D5DBB720EF2D7DFDE1626038473B752B` | `CN=redhat.consulting Lab PQC Root CA` | 2028-11-27 |
| `pqc-poc.apps.demo.redhat.consulting` | `9A8469442D4C37A402C61D6DC0CF8EE6` | `CN=redhat.consulting Lab PQC Root CA` | 2028-11-27 |

All three have ML-DSA-65 public keys and ML-DSA-65 signatures. TLS 1.3
handshakes verify with `mldsa65` and negotiate `X25519MLKEM768`.

Private keys and CSRs are in `/root/pki/mldsa-issue/`.

### ML-KEM certificates from the separate ML-DSA CA

| Domain | Serial | Issuer | Not after |
|---|---|---|---|
| `api.demo.redhat.consulting` | `325E15941A7A53772A9BA36A7A590AD3` | `CN=redhat.consulting Lab ML-KEM Root CA` | 2027-03-08 |
| `*.apps.demo.redhat.consulting` | `D03212C4CF633818F7734E6F487C2922` | `CN=redhat.consulting Lab ML-KEM Root CA` | 2027-03-08 |
| `pqc-poc.apps.demo.redhat.consulting` | `B41FEBC2E72F82B09F05E803424E7A14` | `CN=redhat.consulting Lab ML-KEM Root CA` | 2027-03-08 |

All three have ML-KEM-768 public keys and ML-DSA-65 signatures. KEM
encapsulation/decapsulation using the certificate public key matches. The
certificates are correctly rejected as TLS server certificates.

Artifacts are in `/root/pki/pqc-kem/`.

## 6. Verification

| Check | Result |
|---|---|
| `systemctl is-active pki-tomcatd@pqc-pki-CA.service` | `active` |
| `dsctl localhost status` | `Instance "localhost" is running` |
| `pki-server status pqc-pki-CA` | `Active: True` |
| CA status endpoint | `Status: running`, version 11.9.0 |
| CA signing key/signature | ML-DSA-65 |
| Tomcat SSL certificate | ML-DSA-65, correct SAN |
| CA TLS 1.3 | `mldsa65`, `X25519MLKEM768`, verification OK |
| Admin CLI | `ca-user-show caadmin` succeeds with ML-DSA admin cert |
| Security domain | `PQC-PKI-REDHAT-CONSULTING` |
| DS suffixes | new suffixes present |
| ML-DSA leaves | chain, hostname, issuer, key, signature, TLS all pass |
| ML-KEM leaves | chain, key type, KEM operation, TLS rejection all pass |
| Boot | services return after `wsl --terminate` |
| Evidence suite | **36 passed, 0 failed** |

### Evidence

| Item | Location |
|---|---|
| Report | `pqc/evidence/20261208T191019Z/REPORT.md` |
| Results | `pqc/evidence/20261208T191019Z/results.tsv` |
| Logs | `pqc/evidence/20261208T191019Z/logs/` |
| Public certificates | `pqc/evidence/20261208T191019Z/certs/` |
| Integrity | `pqc/evidence/20261208T191019Z/SHA256SUMS` |
| Windows public copy | `C:\Users\admin\pki-certs` |

The evidence folder contains 64 checksummed files and no private keys.

## 7. Secrets and access

All secret files are root-only (`0600`); `/root/pki` and `/root/pki/evidence`
are `0700`.

| Path | Contents |
|---|---|
| `/root/pki/dm-password` | Directory Manager password |
| `/root/pki/ca.cfg` | Filled `pkispawn` configuration (plain-text secrets) |
| `/root/pki/client-db-password` | CA client NSS DB password |
| `/root/pki/pkcs12-password` | Admin PKCS#12 password |
| `/root/pki/security-domain-password` | Security domain password |
| `/root/pki/admin-password` | Bootstrap admin password |
| `/root/pki/pqc-kem/ca/kem-root-ca.key` | ML-KEM CA private key |
| `/root/pki/backup-passphrase` | Backup encryption passphrase |

Do not commit these files. The repository contains only sanitized templates.

## 8. Backup

| Artifact | Location |
|---|---|
| Encrypted backup | `/root/pki-backup-2026-12-08.tar.gz.gpg` |
| Windows copy | `C:\Users\admin\pki-backups\pki-backup-2026-12-08.tar.gz.gpg` |
| Passphrase | `/root/pki/backup-passphrase` |
| Contents list | `/root/pki/backup-contents.txt` |

The archive contains the CA instance, the Directory Server instance, `/root/pki`, the ML-KEM
CA/leaf material, and LDIF exports. It is AES-256 encrypted; the passphrase is
not inside the archive. Decrypt/list verification passed (201 entries).

## 9. Deviations and follow-ups

### Accepted for this lab

- No RHCS/RHDS entitlement; upstream AppStream packages are used.
- ML-KEM is not supported by Dogtag 11.9 profiles; a separate ML-DSA CA issues
  ML-KEM certificates.
- SELinux is Disabled; FIPS mode is unavailable; WSL is not a certified
  hypervisor.
- `firewalld` and `chrony` are not installed in the offline WSL build. The CA
  is reachable on loopback; add them from RHEL AppStream if the full host
  baseline is required.
- HTTP 8080 remains enabled; restrict it before any wider exposure.

### Follow-ups

1. Replace the Directory Server bootstrap certificate before **2027-12-08** with a
   CA-issued certificate and verify LDAPS.
2. Replace the bootstrap `caadmin` account with named admin and agent accounts.
3. Harden TLS and sessions, and close port 8080 when no longer needed.
4. Decide whether ML-KEM certificates need a subordinate/issuing CA design;
   Dogtag 11.9 cannot issue ML-KEM subject keys directly.
5. Test the CA UI in a browser. ML-DSA certificate authentication is not
   widely supported by browsers; use the `pki` CLI or OpenSSL for now.
6. Add `firewalld`/`chrony` and re-run the host baseline checks.
7. Rotate the ML-KEM leaf certificates before 2027-03-08.

## 10. Recovery notes

- Restore the encrypted archive as root, then fix ownership (`pkiuser` for the
  CA instance, `dirsrv` for the DS instance).
- Start the Directory Server first, then the CA.
- Confirm boot enablement:
  `systemctl enable pki-tomcatd.target pki-tomcatd@pqc-pki-CA.service`.
- `dsctl db2ldif` requires the DS to be stopped. For online exports use
  `dsconf localhost backend export --ldif <file> <backend>`.
- LDAPS commands need the DS trust anchor:
  `ldapsearch -x -H ldaps://pqc-pki.redhat.consulting:636 -o tls_cacert=/root/pki/ds_ca.pem -y /root/pki/dm-password ...`

## 11. References

- [Deployment plan](deployment-plan.md)
- [PQC certificate workflow](../pqc/README.md)
- [Latest evidence](../pqc/evidence/20261208T191019Z/REPORT.md)
- [Requirements checker](../scripts/check-pki-requirements.sh)
- [Smoke test](../scripts/smoke-test-pki.sh)
- [Dogtag PKI project](https://www.dogtagpki.org/)
- [389 Directory Server project](https://www.port389.org/)
