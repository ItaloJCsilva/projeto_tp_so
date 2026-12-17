#!/usr/bin/env bash
# ============================================================
# Instala o PRIMEIRO k3s server (control plane + etcd + worker).
# Execute como root no node1.
#
# Variaveis:
#   NODE_IP       IP fixo deste no na rede local (obrigatorio)
#   FLANNEL_IFACE interface usada entre os nos (opcional, ex.: eth0)
#   K3S_VERSION   versao do k3s (opcional; recomendado fixar)
#
# Exemplo:
#   sudo NODE_IP=192.168.1.11 FLANNEL_IFACE=eth0 bash scripts/k3s-server-1.sh
# ============================================================
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Execute como root: sudo NODE_IP=... bash $0" >&2
  exit 1
fi

NODE_IP="${NODE_IP:?Defina NODE_IP com o IP fixo deste no}"
FLANNEL_IFACE="${FLANNEL_IFACE:-}"
K3S_VERSION="${K3S_VERSION:-}"

ARGS=(
  server
  --cluster-init
  --write-kubeconfig-mode=644
  --node-ip="${NODE_IP}"
  --disable=servicelb
  --disable=traefik
)

if [ -n "${FLANNEL_IFACE}" ]; then
  ARGS+=(--flannel-iface="${FLANNEL_IFACE}")
fi

echo "Instalando o primeiro k3s server em ${NODE_IP}..."
if [ -n "${K3S_VERSION}" ]; then
  curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="${K3S_VERSION}" sh -s - "${ARGS[@]}"
else
  curl -sfL https://get.k3s.io | sh -s - "${ARGS[@]}"
fi

echo "Aguardando a API responder..."
for _ in $(seq 1 60); do
  if k3s kubectl get nodes >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

echo
echo "Nos do cluster:"
k3s kubectl get nodes -o wide

echo
echo "Token para entrar nos outros dois nos:"
cat /var/lib/rancher/k3s/server/node-token

echo
echo "Guarde o token. No node2 e no node3, rode:"
echo "  sudo NODE_IP=<ip-do-no> SERVER_URL=https://${NODE_IP}:6443 K3S_TOKEN=<token> bash scripts/k3s-server-join.sh"
