#!/usr/bin/env bash
# ============================================================
# Importa as imagens da aplicacao no containerd do k3s e baixa
# a imagem do MariaDB. Execute como root em CADA um dos tres nos.
#
# Uso:
#   sudo bash scripts/import-images.sh ./loja-images.tar
#
# Se a imagem do MariaDB ja estiver no tar, o pull e apenas uma
# verificacao. Em ambiente sem internet, pre-carregue a imagem
# do MariaDB em todos os nos antes da apresentacao.
# ============================================================
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Execute como root: sudo bash $0 [loja-images.tar]" >&2
  exit 1
fi

TAR="${1:-loja-images.tar}"

if [ ! -f "${TAR}" ]; then
  echo "Arquivo ${TAR} nao encontrado." >&2
  exit 1
fi

echo "Importando ${TAR} no containerd do k3s..."
k3s ctr images import "${TAR}"

if k3s ctr images ls -q | grep -q 'docker.io/library/mariadb:11.8.10'; then
  echo "Imagem do MariaDB ja importada."
else
  echo "Imagem do MariaDB ausente; tentando baixar do Docker Hub..."
  k3s ctr images pull docker.io/library/mariadb:11.8.10 || {
    echo "AVISO: nao foi possivel baixar mariadb:11.8.10." >&2
    echo "Gere o tar em uma maquina com Docker (scripts/build-images.sh) e importe-o." >&2
    exit 1
  }
fi

echo
echo "Imagens disponiveis:"
k3s ctr images ls | grep -E 'loja-(backend|frontend)|mariadb' || true
