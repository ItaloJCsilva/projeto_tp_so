#!/usr/bin/env bash
# ============================================================
# Aplica os manifestos e espera o banco, o schema e os deploys.
# Rode em uma maquina com kubectl apontando para o cluster.
#
# Antes:
#   - MetalLB instalado e k8s/metallb/*.yaml aplicados
#   - k8s/01-secret.yaml com senhas trocadas
#   - imagens importadas nos tres nos
#
# Uso:
#   bash scripts/deploy.sh
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NS="${NAMESPACE:-loja}"

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl nao encontrado." >&2
  exit 1
fi

if ! kubectl get crd ipaddresspools.metallb.io >/dev/null 2>&1; then
  echo "MetalLB nao instalado. Siga a secao 5 do KUBERNETES_DEPLOY.md." >&2
  exit 1
fi

echo "== Namespace =="
kubectl apply -f "${ROOT}/k8s/00-namespace.yaml"

echo "== MetalLB (pool e anuncio) =="
kubectl apply -f "${ROOT}/k8s/metallb/ipaddresspool.yaml"
kubectl apply -f "${ROOT}/k8s/metallb/l2advertisement.yaml"

echo "== Aplicacao =="
for file in "${ROOT}"/k8s/*.yaml; do
  # O proprio namespace ja foi aplicado e o diretorio metallb nao
  # entra neste glob (apenas *.yaml no nivel de k8s/).
  kubectl apply -f "${file}"
done

echo "== Aguardando o StatefulSet do banco (pode levar alguns minutos no SST) =="
kubectl -n "${NS}" rollout status statefulset/db --timeout=15m

echo "== Aguardando o Job de schema/seed =="
kubectl -n "${NS}" wait --for=condition=complete job/db-init --timeout=15m

echo "== Aguardando backend e frontend =="
kubectl -n "${NS}" rollout status deployment/backend --timeout=10m
kubectl -n "${NS}" rollout status deployment/frontend --timeout=10m

echo "== Aguardando o VIP do MetalLB =="
VIP=""
for _ in $(seq 1 60); do
  VIP="$(kubectl -n "${NS}" get svc frontend -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
  if [ -n "${VIP}" ] && [
