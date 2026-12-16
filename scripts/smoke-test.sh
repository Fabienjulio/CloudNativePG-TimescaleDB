#!/usr/bin/env bash
# End-to-end local verification for a built operand image.
# Usage: ./scripts/smoke-test.sh <image> <pg_major>

set -euo pipefail

IMAGE="${1:?Usage: $0 <image> <pg_major>}"
PG_MAJOR="${2:?Usage: $0 <image> <pg_major>}"

echo "Verifying operand image: ${IMAGE} (PG ${PG_MAJOR})"

# Check runtime UID, shared library linkage, and retained previous versions.
docker run --rm -i -e "PG_MAJOR=${PG_MAJOR}" "$IMAGE" sh -eu <<'SCRIPT'
uid="$(id -u)"
if [ "$uid" -ne 26 ]; then
  echo "Expected UID 26 (CNPG postgres user), got ${uid}" >&2
  exit 1
fi

libdir="/usr/lib/postgresql/${PG_MAJOR}/lib"
missing=0
for so in "${libdir}"/timescaledb*.so; do
  [ -e "$so" ] || continue
  if ldd "$so" | grep -q "not found"; then
    echo "Missing shared library dependency in ${so}:" >&2
    ldd "$so" >&2
    missing=1
  fi
done
[ "$missing" -eq 0 ]

ts_so_count=$(ls -1 "${libdir}"/timescaledb-[0-9]*.so 2>/dev/null | wc -l)
tk_so_count=$(ls -1 "${libdir}"/timescaledb_toolkit-*.so 2>/dev/null | wc -l)
echo "Retained .so files: timescaledb=${ts_so_count}, timescaledb_toolkit=${tk_so_count}"
[ "$ts_so_count" -ge 1 ]
[ "$tk_so_count" -ge 1 ]
SCRIPT

# Boot an ephemeral PostgreSQL instance and verify TSL + Toolkit features.
docker run --rm -i -e "PG_MAJOR=${PG_MAJOR}" "$IMAGE" sh -eu <<'SCRIPT'
export PATH="/usr/lib/postgresql/${PG_MAJOR}/bin:$PATH"
mkdir -p /tmp/pgdata /tmp/pgrun

initdb -D /tmp/pgdata -U postgres --no-instructions >/dev/null

cat >> /tmp/pgdata/postgresql.conf <<'CONF'
shared_preload_libraries = 'timescaledb'
timescaledb.telemetry_level = 'off'
max_locks_per_transaction = 128
listen_addresses = ''
unix_socket_directories = '/tmp/pgrun'
CONF

pg_ctl -D /tmp/pgdata -w start
trap 'pg_ctl -D /tmp/pgdata -m fast -w stop >/dev/null 2>&1 || true' EXIT

psql -X -h /tmp/pgrun -U postgres -d postgres -v ON_ERROR_STOP=1 <<'SQL'
CREATE EXTENSION timescaledb CASCADE;
CREATE EXTENSION timescaledb_toolkit CASCADE;

-- Confirm Community Edition (TSL) is active.
DO $$
BEGIN
  IF current_setting('timescaledb.license') <> 'timescale' THEN
    RAISE EXCEPTION 'Expected timescaledb.license=timescale, got %', current_setting('timescaledb.license');
  END IF;
END $$;

CREATE TABLE ts_smoke (
  time TIMESTAMPTZ NOT NULL,
  device_id TEXT NOT NULL,
  val DOUBLE PRECISION NOT NULL
);
SELECT create_hypertable('ts_smoke', by_range('time'));

INSERT INTO ts_smoke
SELECT now() - (i || ' minutes')::interval, 'dev-1', (i % 100)::double precision
FROM generate_series(1, 120) AS i;

-- TSL compression
ALTER TABLE ts_smoke SET (
  timescaledb.compress,
  timescaledb.compress_segmentby = 'device_id'
);
SELECT compress_chunk(c) FROM show_chunks('ts_smoke') AS c;

-- TSL continuous aggregate
CREATE MATERIALIZED VIEW ts_smoke_hourly
WITH (timescaledb.continuous) AS
SELECT time_bucket('1 hour', time) AS bucket, device_id, avg(val) AS avg_val
FROM ts_smoke
GROUP BY bucket, device_id
WITH NO DATA;

CALL refresh_continuous_aggregate('ts_smoke_hourly', NULL, NULL);

-- TSL retention policy
SELECT add_retention_policy('ts_smoke', INTERVAL '30 days');

-- Toolkit hyperfunction
SELECT approx_percentile(0.95, percentile_agg(val)) AS p95 FROM ts_smoke;

SELECT extname, extversion
FROM pg_extension
WHERE extname IN ('timescaledb', 'timescaledb_toolkit')
ORDER BY extname;
SQL
SCRIPT

echo "Operand smoke test passed."
