#!/usr/bin/env bash
# Ensure TimescaleDB and TimescaleDB Toolkit are enabled in the target database
# and run a rolled-back smoke test without leaving test tables behind.

set -euo pipefail

NAMESPACE="${NAMESPACE:-monitoring}"
CLUSTER_NAME="${CLUSTER_NAME:-timescaledb-cluster}"
DATABASE="${DATABASE:-app}"

primary_pod="$(kubectl get pod -n "$NAMESPACE" \
  -l "cnpg.io/cluster=${CLUSTER_NAME},cnpg.io/instanceRole=primary" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
primary_pod="${primary_pod:-${CLUSTER_NAME}-1}"

if ! kubectl get pod "$primary_pod" -n "$NAMESPACE" >/dev/null 2>&1; then
  echo "Primary pod '${primary_pod}' not found in namespace '${NAMESPACE}'. Run ./cluster-setup.sh first." >&2
  exit 1
fi

echo "Verifying extensions on ${primary_pod} (database: ${DATABASE})..."

# -X skips ~/.psqlrc so TimescaleDB's shared library loader never trips on startup commands.
kubectl exec -i "$primary_pod" -n "$NAMESPACE" -- \
  psql -X -U postgres -d "$DATABASE" -v ON_ERROR_STOP=1 <<'SQL'
CREATE EXTENSION IF NOT EXISTS timescaledb CASCADE;
CREATE EXTENSION IF NOT EXISTS timescaledb_toolkit CASCADE;
SQL

echo "Running rolled-back hypertable and toolkit smoke test..."

kubectl exec -i "$primary_pod" -n "$NAMESPACE" -- \
  psql -X -U postgres -d "$DATABASE" -v ON_ERROR_STOP=1 <<'SQL'
BEGIN;

CREATE TABLE ts_smoke_test (
  time TIMESTAMPTZ NOT NULL,
  value DOUBLE PRECISION NOT NULL
);
SELECT create_hypertable('ts_smoke_test', by_range('time'));
INSERT INTO ts_smoke_test (time, value) VALUES (now(), 42.0), (now() - INTERVAL '1 minute', 21.0);

SELECT count(*) AS smoke_rows FROM ts_smoke_test;
SELECT approx_percentile(0.5, percentile_agg(value)) AS p50 FROM ts_smoke_test;

ROLLBACK;
SQL

echo ""
kubectl exec -i "$primary_pod" -n "$NAMESPACE" -- \
  psql -X -U postgres -d "$DATABASE" -c "
SELECT extname, extversion
FROM pg_extension
WHERE extname IN ('timescaledb', 'timescaledb_toolkit')
ORDER BY extname;"
