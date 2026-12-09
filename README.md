# RHCS PQC PKI — Upstream Dogtag Workaround

Lab deployment of an alternate PQC PKI with an **ML-DSA-65 root CA** on RHEL
10.2 WSL 2. This is **not** a Red Hat Certificate System installation.

> [!IMPORTANT]
> **Subscription workaround.** An RHCS/RHDS subscription or trial was not
> available. The lab therefore uses the packages available in RHEL 10
> AppStream: **Dogtag PKI 11.9.0** (`idm-pki-*`) and **389-ds-base 3.2.0**.
> These are upstream equivalents, not Red Hat Certificate System or Red Hat
> Directory Server. They are unbranded, unsupported by Red Hat, and suitable
> only for this lab. In this repository, “RHCS” refers to the project and the
> unavailable product, not to the deployed CA.

**Status: deployed 2026-12-08.** The lab runs Dogtag PKI 11.9.0 from RHEL 10
AppStream on the `RHEL-10.2-PKI` distro. The CA signing key, Tomcat TLS
certificate, admin certificate, and issued server certificates are ML-DSA-65.
ML-KEM-768 certificates are issued by a separate ML-DSA CA because Dogtag 11.9
has no ML-KEM enrollment profile.

- [Deployment record](docs/deployment-record.md)
- [Deployment plan](docs/deployment-plan.md)
- [PQC certificate workflow](pqc/README.md)
- [Latest evidence](pqc/evidence/20261208T191019Z/REPORT.md)
- [Requirements checker](scripts/check-pki-requirements.sh)
- [Functional smoke test](scripts/smoke-test-pki.sh)
- [Configuration templates](deploy/)

## Endpoints

| Service | Value |
|---|---|
| WSL distro | `RHEL-10.2-PKI` |
| FQDN | `pqc-pki.redhat.consulting` |
| CA web UI | <https://pqc-pki.redhat.consulting:8443/ca/> |
| CA status | <https://pqc-pki.redhat.consulting:8443/ca/admin/ca/getStatus> |
| CA instance | `pqc-pki-CA` |
| Security domain | `PQC-PKI-REDHAT-CONSULTING` |
| Directory Server | `ldaps://pqc-pki.redhat.consulting:636` |
| Directory suffix | `dc=redhat,dc=consulting` |
| CA suffix | `dc=pqc-pki,dc=redhat,dc=consulting` |

## PQC architecture

| Component | Key / signature | Issuer | Purpose |
|---|---|---|---|
| Dogtag CA signing certificate | ML-DSA-65 / ML-DSA-65 | `CN=redhat.consulting Lab PQC Root CA` | Root of the lab PQC PKI |
| Tomcat TLS certificate | ML-DSA-65 / ML-DSA-65 | Dogtag CA | CA endpoint TLS |
| Dogtag admin certificate | ML-DSA-65 / ML-DSA-65 | Dogtag CA | `pki` CLI authentication |
| ML-DSA server certificates | ML-DSA-65 / ML-DSA-65 | Dogtag CA, `caMLDSAServerCert` | TLS server authentication |
| ML-KEM certificates | ML-KEM-768 / ML-DSA-65 | `CN=redhat.consulting Lab ML-KEM Root CA` | KEM experiments only |

The three issued names are:

- `api.demo.redhat.consulting`
- `*.apps.demo.redhat.consulting`
- `pqc-poc.apps.demo.redhat.consulting`

TLS 1.3 tests negotiated:

```text
Signature type: mldsa65
Verification: OK
Negotiated TLS1.3 group: X25519MLKEM768
```

## Verify

Run inside the `RHEL-10.2-PKI` distro as root:

```bash
bash scripts/check-pki-requirements.sh
bash scripts/smoke-test-pki.sh
```

Check the CA identity directly:

```bash
pki-server status pqc-pki-CA

curl -sk https://pqc-pki.redhat.consulting:8443/ca/admin/ca/getStatus

openssl x509 -in /root/pki/ca_signing.crt \
  -noout -subject -issuer

openssl x509 -in /root/pki/ca_signing.crt -noout -text \
  | grep -E 'Public Key Algorithm|Signature Algorithm'
```

Expected CA identity:

```text
subject=CN=redhat.consulting Lab PQC Root CA
issuer=CN=redhat.consulting Lab PQC Root CA
Public Key Algorithm: ML-DSA-65
Signature Algorithm: ML-DSA-65
```

## Evidence

The latest run is in
[pqc/evidence/20261208T191019Z/REPORT.md](pqc/evidence/20261208T191019Z/REPORT.md).

- **36 passed, 0 failed**
- 64 checksummed files
- No private keys in the evidence folder
- Public certificates, logs, results, and environment captured

Verify:

```bash
cd pqc/evidence/20261208T191019Z
sha256sum -c SHA256SUMS
```

## Backup

| Artifact | Location |
|---|---|
| Encrypted backup | `/root/pki-backup-2026-12-08.tar.gz.gpg` |
| Windows copy | `C:\Users\admin\pki-backups\pki-backup-2026-12-08.tar.gz.gpg` |
| Passphrase | `/root/pki/backup-passphrase` |

The backup contains the Dogtag CA instance, the Directory Server instance,
`/root/pki`, and the ML-KEM CA/leaf material. It is AES-256 encrypted. Store
the passphrase separately from the archive.

## Caveats

- This is a private lab CA. It is not publicly trusted.
- Browsers generally do not support ML-DSA certificate authentication yet.
  Use the `pki` CLI or OpenSSL for ML-DSA endpoints. The Tomcat endpoint uses
  an ML-DSA certificate; a browser may fail the TLS handshake.
- ML-KEM certificates are KEM-only and cannot be used for TLS
  `CertificateVerify`. Hybrid `X25519MLKEM768` key exchange works with the
  ML-DSA certificates.
- The ML-KEM CA is separate from the Dogtag CA. Dogtag 11.9 has ML-DSA
  enrollment profiles but no ML-KEM profile.
- `firewalld` and `chrony` are not installed in this offline WSL build; the
  services are reachable on loopback.
- WSL cannot enforce SELinux or provide FIPS mode. Hybrid ML-KEM is not
  FIPS-approved. This is a lab/PoC, not a production deployment.
- The Directory Server bootstrap certificate is self-signed and expires on
  **2027-12-08**. Replace it with a CA-issued certificate as a follow-up.

> **Support boundary.** RHEL on WSL is supported for development and learning,
> not production. The installed `idm-pki-*` and `389-ds-base` packages are the
> alternate upstream packages used because RHCS/RHDS subscriptions were
> unavailable. They are not Red Hat Certificate System or Red Hat Directory
> Server and are not Red Hat-supported.