# PQC certificate workflow

This directory contains the ML-KEM certificate workflow and the full
deployment verifier for the PQC PKI at `pqc-pki.redhat.consulting`.

> [!IMPORTANT]
> **Upstream workaround.** An RHCS/RHDS subscription was not available. The
> deployed CA is **Dogtag PKI 11.9.0** (`idm-pki-*`), not Red Hat Certificate
> System. The directory is **389-ds-base** 3.2.0, not Red Hat Directory Server.
> “RHCS” below refers to the project/requirement and the unavailable product;
> “Dogtag CA” refers to the deployed CA.

## 1. What is issued where

| Certificate type | Issuer | How it is created |
|---|---|---|
| Dogtag CA signing certificate | self-signed | `pkispawn` with an ML-DSA-65 signing key |
| Tomcat TLS certificate | Dogtag CA | `pkispawn` with an ML-DSA-65 SSL server key |
| Dogtag admin certificate | Dogtag CA | `pkispawn` bootstrap administrator |
| ML-DSA server certificates | Dogtag CA | `caMLDSAServerCert` enrollment profile |
| ML-KEM-768 certificates | `CN=redhat.consulting Lab ML-KEM Root CA` | `generate-kem-certs.sh` |

Dogtag 11.9 supports ML-DSA keys and signatures, but it does not provide an
ML-KEM enrollment profile. ML-KEM certificates therefore use a separate
ML-DSA root CA created with OpenSSL. This keeps the Dogtag CA as the ML-DSA
root for authentication while still providing KEM test objects.

ML-KEM is a key encapsulation mechanism. It cannot sign a TLS
`CertificateVerify`, so the ML-KEM certificates are **not** usable as TLS
server certificates. Hybrid ML-KEM key exchange (`X25519MLKEM768`) works with
the ML-DSA certificates.

## 2. Prerequisites

- The `RHEL-10.2-PKI` distro with OpenSSL 3.5+.
- The Dogtag CA `pqc-pki-CA` running.
- The CA client DB `/root/pki/pqc-pki-CA/certs_db` and its password file
  `/root/pki/client-db-password`.
- `/root/pki/ca_signing.crt` exported from the Dogtag CA.

Check:

```bash
openssl version
openssl list -signature-algorithms | grep ML-DSA-65
openssl list -kem-algorithms | grep ML-KEM-768
pki-server status pqc-pki-CA
```

## 3. Issue ML-DSA certificates from the Dogtag CA

The Dogtag CA exposes the `caMLDSAServerCert` profile. For each name:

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

"${PKI[@]}" ca-cert-request-approve <REQUEST_ID> --force
"${PKI[@]}" ca-cert-export <CERT_ID> --output-file "/root/pki/$DOMAIN.crt"
```

Repeat for:

- `*.apps.demo.redhat.consulting`
- `pqc-poc.apps.demo.redhat.consulting`

Verify:

```bash
openssl x509 -in "/root/pki/$DOMAIN.crt" -noout \
  -subject -issuer -dates

openssl x509 -in "/root/pki/$DOMAIN.crt" -noout -text \
  | grep -E 'Public Key Algorithm|Signature Algorithm|DNS:'

openssl verify -CAfile /root/pki/ca_signing.crt \
  -purpose sslserver -verify_hostname "$DOMAIN" \
  "/root/pki/$DOMAIN.crt"
```

Expected issuer:

```text
CN=redhat.consulting Lab PQC Root CA
```

## 4. Generate ML-KEM certificates

```bash
bash pqc/generate-kem-certs.sh
```

Default output:

```text
/root/pki/pqc-kem/
  ca/
    kem-root-ca.key        ML-DSA-65 CA key (0600)
    kem-root-ca.crt        ML-DSA-65 self-signed CA
  leaves/
    <domain>.key           ML-KEM-768 private key
    <domain>.pub           ML-KEM-768 public key
    <domain>.crt           ML-KEM-768 certificate, ML-DSA-65 signature
    <domain>.ext           extension file
  bundles/
    <domain>-mlkem-chain.pem
```

The CA subject is:

```text
CN=redhat.consulting Lab ML-KEM Root CA
```

Override defaults with environment variables:

```bash
BASE_DIR=/root/pki/pqc-kem \
CA_CN='redhat.consulting Lab ML-KEM Root CA' \
CA_DAYS=3650 \
LEAF_DAYS=90 \
MLDSA_ALG=ML-DSA-65 \
MLKEM_ALG=ML-KEM-768 \
bash pqc/generate-kem-certs.sh
```

To use different hostnames, pass them as arguments:

```bash
bash pqc/generate-kem-certs.sh \
  api.demo.redhat.consulting \
  '*.apps.demo.redhat.consulting' \
  pqc-poc.apps.demo.redhat.consulting
```

## 5. Verify ML-KEM certificates

Check the key type and signature:

```bash
openssl x509 -in /root/pki/pqc-kem/leaves/api.demo.redhat.consulting.crt \
  -noout -text | grep -E 'Public Key Algorithm|Signature Algorithm'
```

Expected:

```text
Public Key Algorithm: ML-KEM-768
Signature Algorithm: ML-DSA-65
```

Test encapsulation and decapsulation using the public key extracted from the
certificate:

```bash
cd /root/pki/pqc-kem/leaves
openssl x509 -in api.demo.redhat.consulting.crt -pubkey -noout > /tmp/pub.pem
openssl pkeyutl -encap -inkey /tmp/pub.pem -pubin \
  -out /tmp/ct.bin -secret /tmp/s1.bin
openssl pkeyutl -decap -inkey api.demo.redhat.consulting.key \
  -in /tmp/ct.bin -secret /tmp/s2.bin
cmp /tmp/s1.bin /tmp/s2.bin && echo 'ML-KEM secrets match'
```

Confirm the certificate cannot be used as a TLS server certificate:

```bash
openssl s_server -accept 19444 \
  -cert api.demo.redhat.consulting.crt \
  -key api.demo.redhat.consulting.key \
  -www -tls1_3
```

Expected error:

```text
error setting certificate
... unknown certificate type
```

## 6. TLS 1.3 handshake with an ML-DSA certificate

```bash
cd /root/pki/mldsa-issue
openssl s_server -accept 19443 \
  -cert api.demo.redhat.consulting.crt \
  -key api.demo.redhat.consulting.key \
  -www -tls1_3 -groups X25519MLKEM768 &

openssl s_client -connect 127.0.0.1:19443 -tls1_3 \
  -CAfile /root/pki/ca_signing.crt \
  -verify_hostname api.demo.redhat.consulting \
  -servername api.demo.redhat.consulting \
  -sigalgs mldsa65 -groups X25519MLKEM768 -brief
```

Expected:

```text
Protocol version: TLSv1.3
Signature type: mldsa65
Verification: OK
Negotiated TLS1.3 group: X25519MLKEM768
```

## 7. Full evidence run

```bash
bash pqc/verify-deployment.sh
```

The verifier checks:

- CA service, subsystem, boot enablement, and status endpoint
- CA signing subject and ML-DSA-65 key/signature
- Tomcat SSL certificate and TLS 1.3 handshake
- Admin CLI and security domain
- DS suffixes
- ML-DSA chain, issuer, key, signature, and TLS for all three names
- ML-KEM chain, key, KEM operation, and TLS-server rejection for all three names
- Evidence integrity and absence of private keys

The latest report is
[evidence/20261208T191019Z/REPORT.md](evidence/20261208T191019Z/REPORT.md).
It reports **36 passed, 0 failed**.

## 8. Windows public copy

Public certificates, chain bundles, and the evidence report are copied to:

```text
C:\Users\admin\pki-certs
```

Private keys remain on the WSL host under `/root/pki`. Never copy them into
the repository.

## 9. Caveats

- The ML-KEM CA is separate from the Dogtag CA. A single issuer for both ML-DSA
  and ML-KEM would require Dogtag KEM profile support or a subordinate CA
  design that Dogtag 11.9 does not provide out of the box.
- Browsers generally do not support ML-DSA certificate authentication. Use
  the `pki` CLI or OpenSSL for the ML-DSA endpoints.
- The ML-KEM leaf certificates expire after 90 days by default. Rerun the
  generator to rotate them.
- The Dogtag CA is a private lab CA and is not publicly trusted.
