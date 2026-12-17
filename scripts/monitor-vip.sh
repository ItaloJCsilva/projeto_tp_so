#!/usr/bin/env bash
# ============================================================
# Monitora o VIP uma vez por segundo e mede cada indisponibilidade.
# Rode em uma maquina FORA do cluster (outro PC da mesma rede).
#
# Uso:
#   bash scripts/monitor-vip.sh 192.168.1.240
#   bash scripts/monitor-vip.sh 192.168.1.240 600   # 10 minutos
#
# Saida: horario + codigo HTTP. 200 = no ar; 000 = sem resposta.
#
# Variaveis:
#   INTERVAL=1   intervalo entre testes (segundos)
#   LIMIT=60     limite do requisito; ao final compara o maior
#                intervalo sem resposta com este valor
#
# Codigo de saida: 0 = dentro do limite; 2 = passou do limite.
# ============================================================
set -euo pipefail

VIP="${1:-${VIP:-}}"
DURATION="${2:-${DURATION:-0}}"
INTERVAL="${INTERVAL:-1}"
LIMIT="${LIMIT:-60}"

if [ -z "${VIP}" ]; then
  echo "Uso: bash $0 <VIP> [duracao_em_segundos]" >&2
  exit 1
fi

START="$(date +%s)"
FAIL_START=0
MAX_OUTAGE=0
LAST_NOW="${START}"

record_outage() {
  local seconds="$1"
  if [ "${seconds}" -gt "${MAX_OUTAGE}" ]; then
    MAX_OUTAGE="${seconds}"
  fi
}

echo "Monitorando http://${VIP}/ (Ctrl+C para parar)"
while true; do
  TS="$(date +%T)"
  CODE="$(curl -s -o /dev/null -m 2 -w '%{http_code}' "http://${VIP}/" 2>/dev/null)" || CODE="000"
  printf '%s %s\n' "${TS}" "${CODE}"

  NOW="$(date +%s)"
  LAST_NOW="${NOW}"
  if [ "${CODE}" = "200" ]; then
    if [ "${FAIL_START}" -ne 0 ]; then
      OUTAGE=$((NOW - FAIL_START))
      record_outage "${OUTAGE}"
      echo "  -> recuperou apos ${OUTAGE}s"
      FAIL_START=0
    fi
  else
    if [ "${FAIL_START}" -eq 0 ]; then
      FAIL_START="${NOW}"
    fi
    record_outage "$((NOW - FAIL_START))"
  fi

  if [ "${DURATION}" -gt 0 ] && [ $((NOW - START)) -ge "${DURATION}" ]; then
    break
  fi
  sleep "${INTERVAL}"
done

# Se o monitoramento terminou durante uma queda, conta o trecho
# final que nao chegou a ser recuperado.
if [ "${FAIL_START}" -ne 0 ]; then
  record_outage "$((LAST_NOW - FAIL_START))"
fi

echo
echo "Maior indisponibilidade consecutiva: ${MAX_OUTAGE}s (limite: ${LIMIT}s)"
if [ "${LIMIT}" -gt 0 ] && [ "${MAX_OUTAGE}" -gt "${LIMIT}" ]; then
  echo "RESULTADO: FORA do limite de ${LIMIT}s."
  exit 2
fi
echo "RESULTADO: dentro do limite."
