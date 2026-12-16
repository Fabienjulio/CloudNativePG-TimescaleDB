# CloudNativePG TimescaleDB

[![Build & Publish](https://img.shields.io/github/actions/workflow/status/Fabienjulio/CloudNativePG-TimescaleDB/docker-publish.yml?branch=main&label=build)](https://github.com/Fabienjulio/CloudNativePG-TimescaleDB/actions/workflows/docker-publish.yml)
[![CNPG E2E](https://img.shields.io/github/actions/workflow/status/Fabienjulio/CloudNativePG-TimescaleDB/e2e-cnpg.yml?branch=main&label=cnpg%20e2e)](https://github.com/Fabienjulio/CloudNativePG-TimescaleDB/actions/workflows/e2e-cnpg.yml)
[![Docker Pulls](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fghcr-badge.elias.eu.org%2Fapi%2FFabienjulio%2FCloudNativePG-TimescaleDB%2Fcloudnativepg-timescaledb&query=downloadCount&label=pulls&color=2496ed&logo=docker&logoColor=white)](https://github.com/Fabienjulio/CloudNativePG-TimescaleDB/pkgs/container/cloudnativepg-timescaledb)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17%20%7C%2018-4169E1?logo=postgresql&logoColor=white)](#images)
[![Platforms](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-informational)](#images)
[![Signed](https://img.shields.io/badge/signed-Cosign%20%2B%20SLSA-2ea44f)](#supply-chain-verification)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2B%20TSL-blue)](#licensing)

Production-oriented **TimescaleDB (Community Edition / TSL)** and **TimescaleDB Toolkit** container images for [CloudNativePG](https://cloudnative-pg.io/) on Kubernetes — published as both **multi-arch operand images** (`standard` & `minimal`) and **PostgreSQL 18 OCI Image Volume extensions**.

## Why This Project?

| Approach | TSL Features (Compression, Continuous Aggregates, Retention) | `timescaledb_toolkit` | Multi-Arch (`amd64`/`arm64`) | Upgrade `.so` Retention | Native CNPG UID 26 & SemVer Tags | Works on K8s < 1.33 / PG 17 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **This project (Operand)** | Yes | Yes | Yes | Last 3 releases (both) | Yes | Yes |
| **This project (Image Volume)** | Yes | Yes | Yes | Last 3 releases (both) | Yes | PG 18 + K8s 1.33+ |
| `cloudnative-pg/timescaledb-oss` | No (Apache-2.0 only) | No | Yes | No | Yes | PG 18 + K8s 1.33+ |
| `timescale/timescaledb-ha` | Yes | Yes | Yes | Yes | No (Patroni / UID mismatch) | Workarounds required |

Key design choices:

- **Clean multi-stage builds**: `curl`, `gnupg`, and APT metadata stay in the builder stage and never enter the published runtime image.
- **Built on CNPG `standard` & `minimal` bases**: Avoids the deprecated `-system-` images and pairs cleanly with the [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/).
- **Upgrade-safe by default**: Keeps `.so` and `.sql` files from the previous 3 releases (`KEEP_PREV_VERSIONS=3`) for **both** `timescaledb` and `timescaledb_toolkit` so CNPG rolling updates restart cleanly before `ALTER EXTENSION ... UPDATE` runs.
- **Verified in real Kubernetes**: CI smoke-tests TSL compression, continuous aggregates, retention policies, Toolkit hyperfunctions, shared-library linkage (`ldd`), and runs E2E replication + rolling-upgrade checks against the real CloudNativePG operator in `kind`.
- **Signed & attested**: Multi-arch manifests are signed with keyless Sigstore Cosign, attested with SLSA build provenance, and scanned with Trivy.

---

## Images

All images are published to GitHub Container Registry for **`linux/amd64`** and **`linux/arm64`**, rebuilt twice weekly (Monday & Thursday at 04:00 UTC) and on every `Dockerfile` change.

### 1. Operand Images (`ghcr.io/fabienjulio/cloudnativepg-timescaledb`)

Use these on **any Kubernetes version** (PostgreSQL 17 and 18).

| PostgreSQL | Flavor | Base Image | CNPG-Native Tags |
| :--- | :--- | :--- | :--- |
| 17 | `standard` | `ghcr.io/cloudnative-pg/postgresql:17-standard-bookworm` | `17`, `17.<minor>`, `17-standard-bookworm`, `17.<minor>-ts<ver>-standard-bookworm` |
| 17 | `minimal` | `ghcr.io/cloudnative-pg/postgresql:17-minimal-bookworm` | `17-minimal-bookworm`, `17.<minor>-minimal-bookworm`, `17.<minor>-ts<ver>-minimal-bookworm` |
| 18 | `standard` | `ghcr.io/cloudnative-pg/postgresql:18-standard-trixie` | `18`, `18.<minor>`, `18-standard-trixie`, `18.<minor>-ts<ver>-standard-trixie` |
| 18 | `minimal` | `ghcr.io/cloudnative-pg/postgresql:18-minimal-trixie` | `18-minimal-trixie`, `18.<minor>-minimal-trixie`, `18.<minor>-ts<ver>-minimal-trixie` |

- **Backwards-compatible aliases**: `pg17`, `pg17-latest`, `pg17.<minor>`, `pg18`, `pg18-latest`, `pg18.<minor>` continue to track the `standard` flavor.
- **Digest-pinned catalogs**: Every release workflow run generates ready-to-apply `ClusterImageCatalog` YAML manifests pinned to `@sha256:...` digests (available under the workflow run's `cnpg-cluster-image-catalogs` artifact and job summary).

### 2. OCI Image Volume Extensions (`ghcr.io/fabienjulio/cloudnativepg-timescaledb-ext`)

Built `FROM scratch` (`/lib`, `/share/extension`, `/licenses`) so you can keep the upstream `ghcr.io/cloudnative-pg/postgresql:18-minimal-trixie` image untouched and mount TimescaleDB (TSL) + Toolkit dynamically.

| PostgreSQL | Tags | Requirements |
| :--- | :--- | :--- |
| 18 (`trixie`) | `18`, `18-trixie`, `<ts_ver>-18-trixie` | PG 18+, CNPG 1.29+, Kubernetes 1.35+ (or 1.33/1.34 with `ImageVolume`), `containerd 2.1+` or `CRI-O 1.31+` |

---

## Usage

Requires the [CloudNativePG operator](https://cloudnative-pg.io/documentation/current/installation_upgrade/) installed in your cluster.

### Option A: Operand Image with `ClusterImageCatalog` (Recommended)

Because tags start with the PostgreSQL major version, you can reference them either via `imageName` directly or via an `ImageCatalog` / `ClusterImageCatalog`. In production, pin by `@sha256:...` digest.

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: ClusterImageCatalog
metadata:
  name: timescaledb-standard
spec:
  images:
    - major: 17
      image: ghcr.io/fabienjulio/cloudnativepg-timescaledb:17-standard-bookworm
    - major: 18
      image: ghcr.io/fabienjulio/cloudnativepg-timescaledb:18-standard-trixie
---
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata:
  name: timescaledb-cluster
  namespace: monitoring
spec:
  instances: 2

  imageCatalogRef:
    apiGroup: postgresql.cnpg.io
    kind: ClusterImageCatalog
    name: timescaledb-standard
    major: 17

  resources:
    requests:
      cpu: 500m
      memory: 2Gi
    limits:
      cpu: "2"
      memory: 2Gi

  storage:
    size: 10Gi

  postgresql:
    shared_preload_libraries:
      - timescaledb
    parameters:
      shared_buffers: "512MB"
      effective_cache_size: "1536MB"
      maintenance_work_mem: "256MB"
      work_mem: "16MB"
      max_locks_per_transaction: "128"
      timescaledb.max_background_workers: "4"
      timescaledb.telemetry_level: "off"

  bootstrap:
    initdb:
      database: app
      owner: app
---
# Declarative extension management (CNPG 1.26+)
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata:
  name: timescaledb-app
  namespace: monitoring
spec:
  name: app
  owner: app
  cluster:
    name: timescaledb-cluster
  extensions:
    - name: timescaledb
      ensure: present
    - name: timescaledb_toolkit
      ensure: present
```

### Option B: CNPG Image Volume Extension (PG 18 + K8s 1.33+)

See [kubernetes/cluster-image-volume.yaml](kubernetes/cluster-image-volume.yaml) for the full manifest:

```yaml
spec:
  imageName: ghcr.io/cloudnative-pg/postgresql:18-minimal-trixie
  postgresql:
    shared_preload_libraries:
      - timescaledb
    extensions:
      - name: timescaledb
        image:
          reference: ghcr.io/fabienjulio/cloudnativepg-timescaledb-ext:18-trixie
```

### Quick Local Deployment

Ready-to-use manifests and helper scripts are included under [kubernetes/](kubernetes/):

- [kubernetes/namespace.yaml](kubernetes/namespace.yaml) — `monitoring` namespace
- [kubernetes/imagecatalog-timescaledb.yaml](kubernetes/imagecatalog-timescaledb.yaml) — namespaced `ImageCatalog`
- [kubernetes/clusterimagecatalog-timescaledb.yaml](kubernetes/clusterimagecatalog-timescaledb.yaml) — cluster-wide `ClusterImageCatalog`
- [kubernetes/cluster-timescaledb.yaml](kubernetes/cluster-timescaledb.yaml) — 2-instance `Cluster` sized for 2 GiB pods
- [kubernetes/database-timescaledb.yaml](kubernetes/database-timescaledb.yaml) — declarative `Database` CRD example
- [kubernetes/cluster-image-volume.yaml](kubernetes/cluster-image-volume.yaml) — PG 18 `ImageVolume` cluster example
- [cluster-setup.sh](cluster-setup.sh) & [initialize-db.sh](initialize-db.sh) — deploy and run a rolled-back hypertable + toolkit smoke test

```bash
./cluster-setup.sh
./initialize-db.sh
```

---

## Zero-Downtime Upgrades

Updating the container image upgrades the binaries on disk, not the SQL catalog inside your databases. Because these images retain the previous 3 releases' `.so` and `.sql` files for both `timescaledb` and `timescaledb_toolkit`, CNPG can perform a normal rolling restart without breaking active sessions.

After the rolling update completes, upgrade the extensions in each database using a fresh session with **`psql -X`** (`ALTER EXTENSION timescaledb UPDATE` must be the very first command sent on the connection):

```bash
PRIMARY=$(kubectl get pod -n monitoring \
  -l cnpg.io/cluster=timescaledb-cluster,cnpg.io/instanceRole=primary \
  -o jsonpath='{.items[0].metadata.name}')

kubectl exec -n monitoring "$PRIMARY" -- \
  psql -X -U postgres -d app -c "ALTER EXTENSION timescaledb UPDATE;"

kubectl exec -n monitoring "$PRIMARY" -- \
  psql -X -U postgres -d app -c "ALTER EXTENSION timescaledb_toolkit UPDATE;"
```

If you use a connection pooler (PgBouncer), always run these commands directly against the primary pod rather than through the pooler.

---

## Backups & Restore Notes

- **Physical backups / PITR (Recommended)**: Use the standalone [CloudNativePG Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) (CNPG-I) or Volume Snapshots. Physical backups preserve hypertables, compressed chunks, and continuous aggregates transparently.
- **Logical backups (`pg_dump` / `pg_restore`)**: Follow the [TimescaleDB restore procedure](https://docs.tigerdata.com/self-hosted/latest/backup-and-restore/logical-backup/) — call `SELECT timescaledb_pre_restore();` before restoring and `SELECT timescaledb_post_restore();` afterward so background workers do not interfere with chunk restoration.

---

## Supply-Chain Verification

Verify the keyless Cosign signature on any published tag or digest:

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

---

## Building & Testing Locally

Build and smoke-test an operand image:

```bash
docker build \
  --target operand \
  --build-arg PG_MAJOR=18 \
  --build-arg PG_FLAVOR=standard \
  --build-arg OS_CODENAME=trixie \
  -t cloudnativepg-timescaledb:18 .

./scripts/smoke-test.sh cloudnativepg-timescaledb:18 18
```

Build and smoke-test the PG 18 Image Volume extension against an unmodified CNPG base image:

```bash
docker build \
  --target extension \
  --build-arg PG_MAJOR=18 \
  --build-arg PG_FLAVOR=minimal \
  --build-arg OS_CODENAME=trixie \
  -t cloudnativepg-timescaledb-ext:18 .

./scripts/smoke-test-extension.sh cloudnativepg-timescaledb-ext:18 18 trixie
```

| Build Argument | Default | Description |
| :--- | :--- | :--- |
| `PG_MAJOR` | `17` | PostgreSQL major version (`17`, `18`) |
| `PG_FLAVOR` | `standard` | CNPG base flavor (`standard`, `minimal`) |
| `OS_CODENAME` | `bookworm` | Debian codename matching the CNPG base (`bookworm`, `trixie`) |
| `TS_VERSION` | *(latest)* | Pin a specific `timescaledb-2-postgresql-<major>` Debian package version |
| `TS_TOOLKIT_VERSION` | *(latest)* | Pin a specific `timescaledb-toolkit-postgresql-<major>` Debian package version |
| `KEEP_PREV_VERSIONS` | `3` | Number of previous TimescaleDB & Toolkit releases retained (`0` to disable) |

---

## Licensing

- **Repository files** (`Dockerfile`, CI workflows, Kubernetes manifests, scripts): Licensed under [Apache License 2.0](LICENSE).
- **Redistributed container binaries**: The published images include official Debian packages from Timescale. While core components are Apache-2.0, advanced features in TimescaleDB Community Edition (such as compression, continuous aggregates, retention policies) and parts of TimescaleDB Toolkit are governed by the [Timescale License (TSL)](https://github.com/timescale/timescaledb/blob/main/tsl/LICENSE-TIMESCALE). Review the TSL terms if you intend to offer a managed database-as-a-service (DBaaS).

## References

- [CloudNativePG Documentation](https://cloudnative-pg.io/documentation/current/) & [cloudnative-pg/postgres-containers](https://github.com/cloudnative-pg/postgres-containers)
- [CloudNativePG Extension Image Volumes](https://cloudnative-pg.io/documentation/current/imagevolume_extensions/)
- [TimescaleDB](https://github.com/timescale/timescaledb) & [TimescaleDB Toolkit](https://github.com/timescale/timescaledb-toolkit)
- Originally inspired by [timescale/TimescaleDB-CloudNativePG-VectorSearch](https://github.com/timescale/TimescaleDB-CloudNativePG-VectorSearch)
