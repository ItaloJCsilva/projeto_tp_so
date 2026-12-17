#!/usr/bin/env bash
# ============================================================
# Instala o PRIMEIRO k3s server (control plane + etcd + worker).
# Execute como root no node1.
#
# Variaveis:
#   NODE_IP       IP fixo deste no na rede local (obrigatorio)
#   FLANNEL_IFACE interface usada entre os nos (opcional, ex.: eth0)
#   K3S_VERSION   versao do k3s (opcional; padrao v1.37.4+k3s1)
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
# Versao fixada: reproduz o mesmo binario nos tres nos.
K3S_VERSION="${K3S_VERSION:-v1.37.4+k3s1}"

ARGS=(
  server
  --cluster-init
  --write-kubeconfig-mode=644
  --node-ip="${NODE_IP}"
  --advertise-address="${NODE_IP}"
  --disable=servicelb
  --disable=traefik
  # Orcamento de 60 s para um no morto sair do cluster:
  # - kubelet publica status a cada 5 s (padrao 10 s);
  # - controller-manager avalia os nos a cada 5 s e declara
  #   NotReady apos 20 s sem heartbeat (padrao 40 s);
  # - pods de no NotReady saem dos endpoints na hora;
  # - tolerations de 30 s (padrao 300 s) deixam o scheduler
  #   recriar pods em outro no sem esperar 5 minutos.
  # Os tres server precisam usar exatamente as mesmas flags.
  --kubelet-arg=node-status-update-frequency=5s
  --kube-controller-manager-arg=node-monitor-period=5s
  --kube-controller-manager-arg=node-monitor-grace-period=20s
  --kube-apiserver-arg=default-not-ready-toleration-seconds=30
  --kube-apiserver-arg=default-unreachable-toleration-seconds=30
)

if [ -n "${FLANNEL_IFACE}" ]; then
  ARGS+=(--flannel-iface="${FLANNEL_IFACE}")
fi

echo "Instalando o primeiro k3s server (${K3S_VERSION}) em ${NODE_IP}..."
curl -sfL https://get.k3s.io \
  | INSTALL_K3S_VERSION="${K3S_VERSION}" sh -s - "${ARGS[@]}"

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
