# PQC PKI redeployment evidence

> [!IMPORTANT]
> An RHCS/RHDS subscription was unavailable. This evidence covers the
> alternate upstream stack: Dogtag PKI 11.9.0 (`idm-pki-*`) and
> 389-ds-base 3.2.0. It is not a Red Hat Certificate System deployment.

| Item | Value |
|---|---|
| Generated (UTC) | 2026-12-08T19:10:36Z |
| WSL distro | `RHEL-10.2-PKI` |
| Host | `pqc-pki.redhat.consulting` |
| Dogtag CA instance | `pqc-pki-CA` |
| Security domain | `PQC-PKI-REDHAT-CONSULTING` |
| Dogtag CA signing subject | `CN=redhat.consulting Lab PQC Root CA` |
| Dogtag CA key/signature | ML-DSA-65 |
| ML-KEM CA subject | `CN=redhat.consulting Lab ML-KEM Root CA` |
| OpenSSL | `OpenSSL 3.5.8 25 Aug 2026 (Library: OpenSSL 3.5.8 25 Aug 2026)` |

## Summary

**36 passed, 0 failed.**

The Dogtag CA itself uses an ML-DSA-65 signing key, and its
`caMLDSAServerCert` profile issued ML-DSA-65 server certificates for
all three names. The CA TLS endpoint uses an ML-DSA-65 certificate;
TLS 1.3 negotiated `mldsa65` authentication and `X25519MLKEM768`
key exchange.

ML-KEM certificates are issued by a separate ML-DSA root CA because
Dogtag 11.9 has ML-DSA enrollment profiles but no ML-KEM profile.
They are KEM-only and the TLS-server rejection test proves it.

## Test matrix

| Area | Test | Result | Evidence |
|---|---|---|---|
| CA | CA service active | **PASS** | [logs/ca-service.log](logs/ca-service.log) |
| CA | CA subsystem active | **PASS** | [logs/ca-status.log](logs/ca-status.log) |
| CA | CA and DS enabled at boot | **PASS** | [logs/ca-enabled.log](logs/ca-enabled.log) |
| CA | CA status endpoint running | **PASS** | [logs/ca-http-status.log](logs/ca-http-status.log) |
| CA | CA signing subject is redhat.consulting Lab PQC Root CA | **PASS** | [logs/ca-signing-summary.log](logs/ca-signing-summary.log) |
| CA | CA signing key and signature are ML-DSA-65 | **PASS** | [logs/ca-signing.txt](logs/ca-signing.txt) |
| CA | Tomcat SSL certificate is ML-DSA-65 with correct SAN | **PASS** | [logs/sslserver.txt](logs/sslserver.txt) |
| CA | CA TLS 1.3 uses mldsa65 and X25519MLKEM768 | **PASS** | [logs/tls-ca.log](logs/tls-ca.log) |
| CA | Admin CLI works with ML-DSA admin certificate | **PASS** | [logs/ca-user-show.log](logs/ca-user-show.log) |
| CA | Security domain is PQC-PKI-REDHAT-CONSULTING | **PASS** | [logs/security-domain.log](logs/security-domain.log) |
| DS | DS suffixes are new | **PASS** | [logs/ds-suffixes.log](logs/ds-suffixes.log) |
| ML-DSA | api.demo.redhat.consulting: ML-DSA chain/hostname | **PASS** | [logs/api.demo.redhat.consulting-mldsa-verify.log](logs/api.demo.redhat.consulting-mldsa-verify.log) |
| ML-DSA | api.demo.redhat.consulting: ML-DSA-65 key/signature | **PASS** | [logs/api.demo.redhat.consulting-mldsa.txt](logs/api.demo.redhat.consulting-mldsa.txt) |
| ML-DSA | api.demo.redhat.consulting: issuer is lab PQC root | **PASS** | [logs/api.demo.redhat.consulting-mldsa.txt](logs/api.demo.redhat.consulting-mldsa.txt) |
| ML-DSA | api.demo.redhat.consulting: TLS 1.3 mldsa65 + X25519MLKEM768 | **PASS** | [logs/api.demo.redhat.consulting-mldsa-tls.log](logs/api.demo.redhat.consulting-mldsa-tls.log) |
| ML-DSA | *.apps.demo.redhat.consulting: ML-DSA chain/hostname | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mldsa-verify.log](logs/wildcard.apps.demo.redhat.consulting-mldsa-verify.log) |
| ML-DSA | *.apps.demo.redhat.consulting: ML-DSA-65 key/signature | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mldsa.txt](logs/wildcard.apps.demo.redhat.consulting-mldsa.txt) |
| ML-DSA | *.apps.demo.redhat.consulting: issuer is lab PQC root | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mldsa.txt](logs/wildcard.apps.demo.redhat.consulting-mldsa.txt) |
| ML-DSA | *.apps.demo.redhat.consulting: TLS 1.3 mldsa65 + X25519MLKEM768 | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mldsa-tls.log](logs/wildcard.apps.demo.redhat.consulting-mldsa-tls.log) |
| ML-DSA | pqc-poc.apps.demo.redhat.consulting: ML-DSA chain/hostname | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mldsa-verify.log](logs/pqc-poc.apps.demo.redhat.consulting-mldsa-verify.log) |
| ML-DSA | pqc-poc.apps.demo.redhat.consulting: ML-DSA-65 key/signature | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mldsa.txt](logs/pqc-poc.apps.demo.redhat.consulting-mldsa.txt) |
| ML-DSA | pqc-poc.apps.demo.redhat.consulting: issuer is lab PQC root | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mldsa.txt](logs/pqc-poc.apps.demo.redhat.consulting-mldsa.txt) |
| ML-DSA | pqc-poc.apps.demo.redhat.consulting: TLS 1.3 mldsa65 + X25519MLKEM768 | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mldsa-tls.log](logs/pqc-poc.apps.demo.redhat.consulting-mldsa-tls.log) |
| ML-KEM | ML-KEM CA subject | **PASS** | [logs/kem-ca.log](logs/kem-ca.log) |
| ML-KEM | api.demo.redhat.consulting: ML-KEM chain | **PASS** | [logs/api.demo.redhat.consulting-mlkem-verify.log](logs/api.demo.redhat.consulting-mlkem-verify.log) |
| ML-KEM | api.demo.redhat.consulting: ML-KEM-768 key / ML-DSA-65 signature | **PASS** | [logs/api.demo.redhat.consulting-mlkem.txt](logs/api.demo.redhat.consulting-mlkem.txt) |
| ML-KEM | api.demo.redhat.consulting: KEM encap/decap matches | **PASS** | [logs/api.demo.redhat.consulting-mlkem-kem.log](logs/api.demo.redhat.consulting-mlkem-kem.log) |
| ML-KEM | api.demo.redhat.consulting: ML-KEM cert rejected as TLS server | **PASS** | [logs/api.demo.redhat.consulting-mlkem-tls-server.log](logs/api.demo.redhat.consulting-mlkem-tls-server.log) |
| ML-KEM | *.apps.demo.redhat.consulting: ML-KEM chain | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mlkem-verify.log](logs/wildcard.apps.demo.redhat.consulting-mlkem-verify.log) |
| ML-KEM | *.apps.demo.redhat.consulting: ML-KEM-768 key / ML-DSA-65 signature | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mlkem.txt](logs/wildcard.apps.demo.redhat.consulting-mlkem.txt) |
| ML-KEM | *.apps.demo.redhat.consulting: KEM encap/decap matches | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mlkem-kem.log](logs/wildcard.apps.demo.redhat.consulting-mlkem-kem.log) |
| ML-KEM | *.apps.demo.redhat.consulting: ML-KEM cert rejected as TLS server | **PASS** | [logs/wildcard.apps.demo.redhat.consulting-mlkem-tls-server.log](logs/wildcard.apps.demo.redhat.consulting-mlkem-tls-server.log) |
| ML-KEM | pqc-poc.apps.demo.redhat.consulting: ML-KEM chain | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mlkem-verify.log](logs/pqc-poc.apps.demo.redhat.consulting-mlkem-verify.log) |
| ML-KEM | pqc-poc.apps.demo.redhat.consulting: ML-KEM-768 key / ML-DSA-65 signature | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mlkem.txt](logs/pqc-poc.apps.demo.redhat.consulting-mlkem.txt) |
| ML-KEM | pqc-poc.apps.demo.redhat.consulting: KEM encap/decap matches | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mlkem-kem.log](logs/pqc-poc.apps.demo.redhat.consulting-mlkem-kem.log) |
| ML-KEM | pqc-poc.apps.demo.redhat.consulting: ML-KEM cert rejected as TLS server | **PASS** | [logs/pqc-poc.apps.demo.redhat.consulting-mlkem-tls-server.log](logs/pqc-poc.apps.demo.redhat.consulting-mlkem-tls-server.log) |

## Certificates

| Domain | Type | Serial | Issuer | Key | Signature | Not after |
|---|---|---|---|---|---|---|
| `api.demo.redhat.consulting` | MLDSA | `0D1FC97358CE60175F51FFE8EF2699B7` | CN=redhat.consulting Lab PQC Root CA | ML-DSA-65 | ML-DSA-65 | Nov 27 19:05:38 2028 GMT |
| `api.demo.redhat.consulting` | MLKEM | `325E15941A7A53772A9BA36A7A590AD3` | CN=redhat.consulting Lab ML-KEM Root CA | ML-KEM-768 | ML-DSA-65 | Mar  8 19:07:42 2027 GMT |
| `*.apps.demo.redhat.consulting` | MLDSA | `D5DBB720EF2D7DFDE1626038473B752B` | CN=redhat.consulting Lab PQC Root CA | ML-DSA-65 | ML-DSA-65 | Nov 27 19:06:24 2028 GMT |
| `*.apps.demo.redhat.consulting` | MLKEM | `D03212C4CF633818F7734E6F487C2922` | CN=redhat.consulting Lab ML-KEM Root CA | ML-KEM-768 | ML-DSA-65 | Mar  8 19:07:42 2027 GMT |
| `pqc-poc.apps.demo.redhat.consulting` | MLDSA | `9A8469442D4C37A402C61D6DC0CF8EE6` | CN=redhat.consulting Lab PQC Root CA | ML-DSA-65 | ML-DSA-65 | Nov 27 19:06:34 2028 GMT |
| `pqc-poc.apps.demo.redhat.consulting` | MLKEM | `B41FEBC2E72F82B09F05E803424E7A14` | CN=redhat.consulting Lab ML-KEM Root CA | ML-KEM-768 | ML-DSA-65 | Mar  8 19:07:42 2027 GMT |

## Reproduce

```bash
systemctl status pki-tomcatd@pqc-pki-CA.service
pki-server status pqc-pki-CA
curl -sk https://pqc-pki.redhat.consulting:8443/ca/admin/ca/getStatus
openssl x509 -in /root/pki/ca_signing.crt -noout -subject -issuer
```

Integrity:

```bash
cd <this directory>
sha256sum -c SHA256SUMS
```
