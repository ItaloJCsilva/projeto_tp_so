#!/usr/bin/env bash
# ============================================================
# Aplica todos os manifestos na ordem correta e espera o cluster
# ficar saudavel: Galera, schema/seed, backend, frontend e VIP.
#
# Rode em uma maquina com kubectl apontando para o cluster.
#
# Antes:
#   - MetalLB instalado (secao 5 do KUBERNETES_DEPLOY.md);
#   - k8s/metallb/ipaddresspool.yaml com o VIP da sua rede;
#   - k8s/01-secret.yaml com as senhas trocadas;
#   - imagens loja-frontend:1.0 e loja-backend:1.0 importadas
#     nos tres nos (scripts/import-images.sh).
#
# Uso:
#   bash scripts/deploy.sh
#
# Variaveis opcionais:
#   NAMESPACE=loja DB_TIMEOUT=15m APP_TIMEOUT=10m
#   ALLOW_PLACEHOLDER_VIP=1  (permite seguir com o VIP de exemplo)
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NS="${NAMESPACE:-loja}"
DB_TIMEOUT="${DB_TIMEOUT:-15m}"
APP_TIMEOUT="${APP_TIMEOUT:-10m}"
JOB_TIMEOUT="${JOB_TIMEOUT:-15m}"
VIP_PLACEHOLDER="192.168.1.240"

log() { printf '\n== %s ==\n' "$*"; }
die() { printf 'ERRO: %s\n' "$*" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || die "kubectl nao encontrado."
command -v curl >/dev/null 2>&1 || die "curl nao encontrado."

kubectl cluster-info >/dev/null 2>&1 \
  || die "kubectl nao consegue falar com o cluster. Confira o kubeconfig."
kubectl get crd ipaddresspools.metallb.io >/dev/null 2>&1 \
  || die "MetalLB nao instalado. Siga a secao 5 do KUBERNETES_DEPLOY.md."

# O erro mais comum e esquecer de trocar o VIP de exemplo. O grep
# olha apenas a linha do endereco (comentarios comecam com "#").
if grep -Eq '^[[:space:]]*-[[:space:]]*192\.168\.1\.240/32' \
     "${ROOT}/k8s/metallb/ipaddresspool.yaml"; then
  if [ "${ALLOW_PLACEHOLDER_VIP:-0}" != "1" ]; then
    die "k8s/metallb/ipaddresspool.yaml ainda usa o VIP de exemplo ${VIP_PLACEHOLDER}.
     Troque pelo IP livre da sua rede ou rode com ALLOW_PLACEHOLDER_VIP=1."
  fi
  printf 'AVISO: seguindo com o VIP de exemplo %s.\n' "${VIP_PLACEHOLDER}" >&2
fi

log "Namespace"
kubectl apply -f "${ROOT}/k8s/00-namespace.yaml"

log "MetalLB: pool e anuncio L2"
kubectl apply -f "${ROOT}/k8s/metallb/ipaddresspool.yaml"
kubectl apply -f "${ROOT}/k8s/metallb/l2advertisement.yaml"

log "Configuracao, segredos, Galera e Services"
kubectl apply -f "${ROOT}/k8s/01-secret.yaml"
kubectl apply -f "${ROOT}/k8s/02-configmap.yaml"
kubectl apply -f "${ROOT}/k8s/03-galera-config.yaml"
kubectl apply -f "${ROOT}/k8s/04-database.yaml"

log "Aguardando o Galera formar o cluster (o SST inicial pode demorar)"
kubectl -n "${NS}" rollout status statefulset/db --timeout="${DB_TIMEOUT}"

log "Schema e dados iniciais (Job db-init)"
kubectl apply -f "${ROOT}/k8s/05-db-sql-configmap.yaml"

# Se o Job ja existiu e falhou, reaplicar nao o reinicia. Mostra os
# logs e para, em vez de esperar 15 minutos por um Job morto.
if kubectl -n "${NS}" get job db-init >/dev/null 2>&1; then
  FAILED="$(kubectl -n "${NS}" get job db-init \
    -o jsonpath='{.status.conditions[?(@.type=="Failed")].status}' 2>/dev/null || true)"
  if [ "${FAILED}" = "True" ]; then
    kubectl -n "${NS}" logs job/db-init --tail=100 || true
    die "O Job db-init falhou. Corrija a causa, apague com
     kubectl -n ${NS} delete job db-init
     e rode este script de novo."
  fi
fi

kubectl apply -f "${ROOT}/k8s/06-db-init-job.yaml"
if ! kubectl -n "${NS}" wait --for=condition=complete job/db-init --timeout="${JOB_TIMEOUT}"; then
  kubectl -n "${NS}" logs job/db-init --tail=100 || true
  die "O Job db-init nao concluiu em ${JOB_TIMEOUT}."
fi

log "Backend, frontend e HPA"
kubectl apply -f "${ROOT}/k8s/07-backend.yaml"
kubectl apply -f "${ROOT}/k8s/08-frontend.yaml"
kubectl apply -f "${ROOT}/k8s/09-hpa.yaml"

kubectl -n "${NS}" rollout status deployment/backend --timeout="${APP_TIMEOUT}"
kubectl -n "${NS}" rollout status deployment/frontend --timeout="${APP_TIMEOUT}"

log "Aguardando o VIP do MetalLB"
VIP=""
for _ in $(seq 1 60); do
  VIP="$(kubectl -n "${NS}" get svc frontend \
    -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
  [ -n "${VIP}" ] && break
  sleep 2
done
[ -n "${VIP}" ] || die "O Service frontend nao recebeu VIP.
     Veja: kubectl -n metallb-system get pods
           kubectl -n metallb-system logs ds/speaker"

log "Teste HTTP via VIP"
CODE=""
for _ in $(seq 1 30); do
  CODE="$(curl -s -o /dev/null -m 3 -w '%{http_code}' "http://${VIP}/" 2>/dev/null || true)"
  [ "${CODE}" = "200" ] && break
  sleep 2
done
printf 'HTTP %s em http://%s/\n' "${CODE:-000}" "${VIP}"

log "Estado final"
kubectl -n "${NS}" get pods -o wide
printf '\nAplicacao disponivel em http://%s/\n' "${VIP}"
