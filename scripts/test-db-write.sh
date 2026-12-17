#!/usr/bin/env bash
# ============================================================
# Testa escrita e consistencia no Galera:
#   1. cria uma tabela de teste (se ainda nao existir);
#   2. grava uma linha com um marcador unico usando um pod vivo;
#   3. le o marcador em TODOS os pods do banco que responderem.
#
# Use antes e depois de derrubar uma maquina para provar que o
# banco continua aceitando escritas e que o dado foi replicado.
# A tabela lojadb.teste_resiliencia fica no banco; remova-a se
# quiser (DROP TABLE lojadb.teste_resiliencia;).
#
# Uso:
#   bash scripts/test-db-write.sh
# ============================================================
set -euo pipefail

NS="${NAMESPACE:-loja}"
PODS=(db-0 db-1 db-2)
MARK="teste-$(date +%Y%m%d-%H%M%S)-$$"
FAIL=0

sql_exec() {
  local pod="$1" sql="$2"
  kubectl -n "${NS}" exec "${pod}" -- \
    mariadb --defaults-extra-file=/run/mysqld/.loja-probe.cnf \
      -N -B -e "${sql}"
}

CREATE_SQL="CREATE TABLE IF NOT EXISTS lojadb.teste_resiliencia (
  id BIGINT NOT NULL AUTO_INCREMENT,
  marcador VARCHAR(80) NOT NULL,
  criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uk_teste_marcador (marcador)
) ENGINE=InnoDB"

INSERT_SQL="INSERT INTO lojadb.teste_resiliencia (marcador) VALUES ('${MARK}')"
SELECT_SQL="SELECT COUNT(*) FROM lojadb.teste_resiliencia WHERE marcador='${MARK}'"

echo "Marcador: ${MARK}"
echo

echo "== Gravando (tentando nos nesta ordem: ${PODS[*]}) =="
WRITE_POD=""
for pod in "${PODS[@]}"; do
  if ! kubectl -n "${NS}" get pod "${pod}" >/dev/null 2>&1; then
    echo "${pod}: pod nao existe"
    continue
  fi
  if sql_exec "${pod}" "${CREATE_SQL}" 2>/dev/null && \
     sql_exec "${pod}" "${INSERT_SQL}" 2>/dev/null; then
    echo "${pod}: escrita OK"
    WRITE_POD="${pod}"
    break
  fi
  echo "${pod}: indisponivel para escrita"
done

if [ -z "${WRITE_POD}" ]; then
  echo
  echo "FALHA: nenhum pod aceitou a escrita."
  exit 1
fi

echo
echo "== Lendo o marcador em cada pod =="
for pod in "${PODS[@]}"; do
  if ! kubectl -n "${NS}" get pod "${pod}" >/dev/null 2>&1; then
    echo "${pod}: ausente (pulando)"
    continue
  fi
  COUNT="$(sql_exec "${pod}" "${SELECT_SQL}" 2>/dev/null || true)"
  if [ -z "${COUNT}" ]; then
    echo "${pod}: sem resposta (pulando)"
    continue
  fi
  if [ "${COUNT}" = "1" ]; then
    echo "${pod}: viu o marcador (count=${COUNT})"
  else
    echo "${pod}: FALHA (count=${COUNT})"
    FAIL=1
  fi
done

echo
if [ "${FAIL}" -ne 0 ]; then
  echo "RESULTADO: inconsistente em algum pod que respondeu."
  exit 1
fi
echo "RESULTADO: escrita confirmada e replica nos pods disponiveis."
