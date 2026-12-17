#!/usr/bin/env bash
# ============================================================
# Entra no cluster como k3s SERVER (control plane + etcd + worker).
# Execute como root no node2 e no node3.
#
# Variaveis:
#   NODE_IP       IP fixo deste no (obrigatorio)
#   SERVER_URL    https://IP_DO_NODE1:6443 (obrigatorio)
#   K3S_TOKEN     token lido em /var/lib/rancher/k3s/server/node-token (obrigatorio)
#   FLANNEL_IFACE interface usada entre os nos (opcional)
#   K3S_VERSION   versao do k3s (deve ser a mesma do node1; opcional)
#
# Exemplo:
#   sudo NODE_IP=192.168.1.12 SERVER_URL=https://192.168.1.11:6443 \
#     K3S_TOKEN=K10... FLANNEL_IFACE=eth0 bash scripts/k3s-server-join.sh
# ============================================================
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Execute como root: sudo NODE_IP=... SERVER_URL=... K3S_TOKEN=... bash $0" >&2
  exit 1
fi

NODE_IP="${NODE_IP:?Defina NODE_IP com o IP fixo deste no}"
SERVER_URL="${SERVER_URL:?Defina SERVER_URL com https://IP_DO_NODE1:6443}"
K3S_TOKEN="${K3S_TOKEN:?Defina K3S_TOKEN com o token do node1}"
FLANNEL_IFACE="${FLANNEL_IFACE:-}"
K3S_VERSION="${K3S_VERSION:-}"

ARGS=(
  server
  --server "${SERVER_URL}"
  --write-kubeconfig-mode=644
  --node-ip="${NODE_IP}"
  --disable=servicelb
  --disable=traefik
)

if [ -n "${FLANNEL_IFACE}" ]; then
  ARGS+=(--flannel-iface="${FLANNEL_IFACE}")
fi

echo "Entrando no cluster em ${SERVER_URL} a partir de ${NODE_IP}..."
if [ -n "${K3S_VERSION}" ]; then
  curl -sfL https://get.k3s.io | K3S_TOKEN="${K3S_TOKEN}" INSTALL_K3S_VERSION="${K3S_VERSION}" sh -s - "${ARGS[@]}"
else
  curl -sfL https://get.k3s.io | K3S_TOKEN="${K3S_TOKEN}" sh -s - "${ARGS[@]}"
fi

echo "Aguardando o k3s local..."
for _ in $(seq 1 60); do
  if k3s kubectl get nodes >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

echo
echo "Nos do cluster (visao deste no):"
k3s kubectl get nodes -o wide
