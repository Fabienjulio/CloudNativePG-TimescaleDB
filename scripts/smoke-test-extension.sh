#!/usr/bin/env bash
# Verifies the FROM scratch CNPG Image Volume extension by mounting it read-only
# into an unmodified official CloudNativePG PostgreSQL 18+ minimal container.
# Usage: ./scripts/smoke-test-extension.sh <ext_image> [pg_major] [os_codename]

set -euo pipefail

EXT_IMAGE="${1:?Usage: $0 <ext_image> [pg_major] [os_codename]}"
PG_MAJOR="${2:-18}"
OS_CODENAME="${3:-trixie}"
BASE_IMAGE="ghcr.io/cloudnative-pg/postgresql:${PG_MAJOR}-minimal-${OS_CODENAME}"

tmpdir="$(mktemp -d)"
cid=""
cleanup() {
  [ -n "$cid" ] && docker rm -f "$cid" >/dev/null 2>&1 || true
  rm -rf "$tmpdir"
}
trap cleanup EXIT

echo "Extracting Image Volume filesystem from ${EXT_IMAGE}..."
cid="$(docker create "$EXT_IMAGE" /noop)"
docker export "$cid" | tar -C "$tmpdir" -xf -
chmod -R a+rX "$tmpdir"

for required in lib share/extension licenses/NOTICE; do
  if [ ! -e "${tmpdir}/${required}" ]; then
    echo "Missing expected Image Volume path: /${required}" >&2
    exit 1
  fi
done

echo "Testing mounted extension against unmodified ${BASE_IMAGE}..."
docker run --rm -i \
  -v "${tmpdir}:/extensions/timescaledb:ro" \
  -e "PG_MAJOR=${PG_MAJOR}" \
  "$BASE_IMAGE" sh -eu <<'SCRIPT'
export PATH="/usr/lib/postgresql/${PG_MAJOR}/bin:$PATH"

missing=0
for so in /extensions/timescaledb/lib/timescaledb*.so; do
  [ -e "$so" ] || continue
  if ldd "$so" | grep -q "not found"; then
    echo "Missing runtime dependency in ${so}:" >&2
    ldd "$so" >&2
    missing=1
  fi
done
[ "$missing" -eq 0 ]

mkdir -p /tmp/pgdata /tmp/pgrun
initdb -D /tmp/pgdata -U postgres --no-instructions >/dev/null

# Match the exact GUCs CNPG writes to postgresql.conf when mounting an Image Volume.
cat >> /tmp/pgdata/postgresql.conf <<'CONF'
shared_preload_libraries = 'timescaledb'
dynamic_library_path = '/extensions/timescaledb/lib:$libdir'
extension_control_path = '/extensions/timescaledb/share:$system'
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

DO $$
BEGIN
  IF current_setting('timescaledb.license') <> 'timescale' THEN
    RAISE EXCEPTION 'Expected timescaledb.license=timescale, got %', current_setting('timescaledb.license');
  END IF;
END $$;

CREATE TABLE ext_smoke (
  time TIMESTAMPTZ NOT NULL,
  device_id TEXT NOT NULL,
  val DOUBLE PRECISION NOT NULL
);
SELECT create_hypertable('ext_smoke', by_range('time'));

INSERT INTO ext_smoke
SELECT now() - (i || ' minutes')::interval, 'dev-1', (i % 50)::double precision
FROM generate_series(1, 60) AS i;

ALTER TABLE ext_smoke SET (
  timescaledb.compress,
  timescaledb.compress_segmentby = 'device_id'
);
SELECT compress_chunk(c) FROM show_chunks('ext_smoke') AS c;

SELECT approx_percentile(0.95, percentile_agg(val)) AS p95 FROM ext_smoke;
SQL
SCRIPT

echo "Image Volume extension smoke test passed."
