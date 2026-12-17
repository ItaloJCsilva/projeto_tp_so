#!/usr/bin/env bash
# ============================================================
# Builda as imagens da aplicacao, baixa a imagem do MariaDB e
# gera um unico tar para importar nos tres nos do k3s.
# Assim os nos nao dependem do Docker Hub durante o deploy.
#
# Requer Docker. No Windows, use o Docker Desktop (Linux containers).
# Em Mac com Apple Silicon, o padrao linux/amd64 garante que a
# imagem rode nos nos Linux do cluster.
#
# Uso:
#   bash scripts/build-images.sh
#   PLATFORM=linux/arm64 bash scripts/build-images.sh
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

PLATFORM="${PLATFORM:-linux/amd64}"
TAR="${TAR:-${ROOT}/loja-images.tar}"
MARIADB_IMAGE="${MARIADB_IMAGE:-mariadb:11.8.10}"

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker nao encontrado. Instale o Docker ou build as imagens em outra maquina." >&2
  exit 1
fi

echo "Buildando backend (${PLATFORM})..."
docker build --platform "${PLATFORM}" -t loja-backend:1.0 ./back/demo

echo "Buildando frontend (${PLATFORM})..."
docker build --platform "${PLATFORM}" -t loja-frontend:1.0 ./frontend

echo "Baixando ${MARIADB_IMAGE} (${PLATFORM})..."
docker pull --platform "${PLATFORM}" "${MARIADB_IMAGE}"

echo "Exportando para ${TAR}..."
docker save loja-backend:1.0 loja-frontend:1.0 "${MARIADB_IMAGE}" -o "${TAR}"

echo
echo "OK. Leve ${TAR} para cada no e rode:"
echo "  sudo bash scripts/import-images.sh ${TAR}"
