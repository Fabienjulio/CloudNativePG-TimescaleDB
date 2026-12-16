#!/usr/bin/env bash
# Deploy the sample CNPG TimescaleDB cluster and wait for all instances to become ready.
# Override defaults with NAMESPACE, CLUSTER_NAME, or DATABASE environment variables.

set -euo pipefail

NAMESPACE="${NAMESPACE:-monitoring}"
CLUSTER_NAME="${CLUSTER_NAME:-timescaledb-cluster}"
DATABASE="${DATABASE:-app}"

log() { printf '[setup] %s\n' "$*"; }

log "Applying namespace, image catalog, and cluster manifests..."
kubectl apply -f kubernetes/namespace.yaml
kubectl apply -f kubernetes/imagecatalog-timescaledb.yaml
kubectl apply -f kubernetes/cluster-timescaledb.yaml

log "Waiting for cluster pods in namespace '${NAMESPACE}'..."
for i in $(seq 1 60); do
  pod_count="$(kubectl get pods -n "$NAMESPACE" -l "cnpg.io/cluster=${CLUSTER_NAME}" --no-headers 2>/dev/null | wc -l || true)"
  if [ "${pod_count:-0}" -gt 0 ]; then
    break
  fi
  if [ "$i" -eq 60 ]; then
    echo "Timed out waiting for CNPG to create cluster pods." >&2
    exit 1
  fi
  sleep 2
done

kubectl wait --for=condition=ready pod \
  -l "cnpg.io/cluster=${CLUSTER_NAME}" \
  -n "$NAMESPACE" \
  --timeout=400s

primary_pod="$(kubectl get pod -n "$NAMESPACE" \
  -l "cnpg.io/cluster=${CLUSTER_NAME},cnpg.io/instanceRole=primary" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
primary_pod="${primary_pod:-${CLUSTER_NAME}-1}"

echo ""
kubectl get cluster,pods,svc -n "$NAMESPACE" -l "cnpg.io/cluster=${CLUSTER_NAME}"

cat <<EOF

Cluster ready:
  Namespace : ${NAMESPACE}
  Primary   : ${primary_pod}
  RW Service: ${CLUSTER_NAME}-rw.${NAMESPACE}.svc
  Database  : ${DATABASE}

Next step:
  ./initialize-db.sh
EOF
