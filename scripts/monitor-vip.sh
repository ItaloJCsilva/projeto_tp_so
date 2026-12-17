#!/usr/bin/env bash
# ============================================================
# Monitora o VIP uma vez por segundo e mostra o tempo de cada
# indisponibilidade. Rode em uma maquina FORA do cluster.
#
# Uso:
#   bash scripts/monitor-vip.sh 192.168.1.240
#   bash scripts/monitor-vip.sh 192.168.1.240 600   # 10 minutos
#
# Saida: horario + codigo HTTP. 200 = no ar; 000 = sem resposta.
# ============================================================
set -euo pipefail

VIP="${1:-${VIP:-}}"
DURATION="${2:-${DURATION:-0}}"
INTERVAL="${INTERVAL:-1}"

if [ -z "${VIP}" ]; then
  echo "Uso: bash $0 <VIP> [duracao_em_segundos]" >&2
  exit 1
fi

START="$(date +%s)"
FAIL_START=0
MAX_OUTAGE=0

echo "Monitorando http://${VIP}/ (Ctrl+C para parar)"
while true; do
  TS="$(date +%T)"
  CODE="$(curl -s -o /dev/null -m 2 -w '%{http_code}' "http://${VIP}/" 2>/dev/null)" || CODE="000"
  printf '%s %s\n' "${TS}" "${CODE}"

  NOW="$(date +%s)"
  if [ "${CODE}" = "200" ]; then
    if [ "${FAIL_START}" -ne 0 ]; then
      OUTAGE=$((NOW - FAIL_START))
      echo "  -> recuperou apos ${OUTAGE}s"
      FAIL_START=0
    fi
  else
    if [ "${FAIL_START}" -eq 0 ]; then
      FAIL_START="${NOW}"
    fi
    OUTAGE=$((NOW - FAIL_START))
    if [ "${OUTAGE}" -gt "${MAX_OUTAGE}" ]; then
      MAX_OUTAGE="${OUTAGE}"
    fi
  fi

  if [ "${DURATION}" -gt 0 ] && [ $((NOW - START)) -ge "${DURATION}" ]; then
    break
  fi
  sleep "${INTERVAL}"
done

echo "Maior indisponibilidade consecutiva: ${MAX_OUTAGE}s"
