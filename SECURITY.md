# Security Policy

## Scope

This repository packages official upstream binaries from:

- [CloudNativePG PostgreSQL images](https://github.com/cloudnative-pg/postgres-containers) (`ghcr.io/cloudnative-pg/postgresql`)
- [TimescaleDB](https://github.com/timescale/timescaledb) and [TimescaleDB Toolkit](https://github.com/timescale/timescaledb-toolkit) Debian packages from PackageCloud

Issues in our build definition, CI/CD pipelines, Kubernetes manifests, or helper scripts are tracked here. Vulnerabilities inside PostgreSQL or TimescaleDB themselves should also be reported to the respective upstream security teams.

## Reporting a Vulnerability

Please report security issues privately through GitHub Security Advisories:

https://github.com/Fabienjulio/CloudNativePG-TimescaleDB/security/advisories/new

Avoid opening public issues for unpatched security vulnerabilities.

## Supply-Chain Controls

- **Rebuilds:** Scheduled twice weekly (Monday and Thursday at 04:00 UTC) plus manual dispatches when urgent upstream PostgreSQL or TimescaleDB security releases ship.
- **Minimal runtime surface:** Multi-stage builds keep `curl`, `gnupg`, and APT package lists out of the published operand images. The PG 18 Image Volume target is built `FROM scratch`.
- **Vulnerability scanning:** Every build is scanned with Trivy and SARIF reports are published to the repository's GitHub Security tab.
- **Image signing & provenance:** Every published multi-arch manifest is signed with keyless Sigstore Cosign (GitHub Actions OIDC) and accompanied by a SLSA build provenance attestation.

## Verifying Published Images

Verify the Cosign signature:

```bash
cosign verify \
  --certificate-identity-regexp="^https://github\.com/Fabienjulio/CloudNativePG-TimescaleDB/\.github/workflows/docker-publish\.yml@refs/heads/main$" \
  --certificate-oidc-issuer="https://token.actions.githubusercontent.com" \
  ghcr.io/fabienjulio/cloudnativepg-timescaledb:17-standard-bookworm
```

Verify the GitHub SLSA build provenance attestation:

```bash
gh attestation verify \
  oci://ghcr.io/fabienjulio/cloudnativepg-timescaledb:17-standard-bookworm \
  --repo Fabienjulio/CloudNativePG-TimescaleDB
```
