#!/usr/bin/env bash
# ============================================================
# Valida a distribuicao das replicas, o VIP e o estado do Galera.
# Rode com o cluster saudavel (tres nos Ready).
#
# Codigo de saida: 0 = tudo certo; 1 = alguma verificacao falhou.
# ============================================================
set -euo pipefail

NS="${NAMESPACE:-loja}"
FAIL=0

echo "== Nos =="
kubectl get nodes -o wide

echo
echo "== Pods da aplicacao =="
kubectl -n "${NS}" get pods -o wide

echo
echo "== Distribuicao (uma replica por no no estado estavel) =="
for comp in frontend backend db; do
  mapfile -t nodes < <(kubectl -n "${NS}" get pods -l "app=${comp}" \
    --field-selector=status.phase=Running \
    -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | sed '/^$/d' | sort)
  total="${#nodes[@]}"
  unique="$(printf '%s\n' "${nodes[@]}" | sort -u | sed '/^$/d' | wc -l | tr -d ' ')"
  printf '%-10s %s pods em %s nos\n' "${comp}" "${total}" "${unique}"
  if [ "${total}" -lt 3 ] || [ "${unique}" -lt 3 ]; then
    echo "  FALHA: esperado 3 pods em 3 nos diferentes."
    FAIL=1
  fi
done

echo
echo "== Services =="
kubectl -n "${NS}" get svc

echo
echo "== Endpoints =="
kubectl -n "${NS}" get endpoints

echo
echo "== HPA =="
kubectl -n "${NS}" get hpa

echo
echo "== MetalLB =="
kubectl -n metallb-system get ipaddresspool,l2advertisement 2>/dev/null || true

VIP="$(kubectl -n "${NS}" get svc frontend -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
echo
if [ -n "${VIP}" ]; then
  echo "VIP: ${VIP}"
  CODE="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://${VIP}/" 2>/dev/null || true)"
  printf 'HTTP via VIP: %s\n' "${CODE:-000}"
  [ "${CODE}" = "200" ] || { echo "  FALHA: o VIP nao respondeu 200."; FAIL=1; }
else
  echo "FALHA: VIP ainda pendente."
  FAIL=1
fi

echo
echo "== Galera =="
POD="$(kubectl -n "${NS}" get pod -l app=db -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
if [ -n "${POD}" ]; then
  STATUS="$(kubectl -n "${NS}" exec "${POD}" -- bash -lc \
    'mariadb --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
       -e "SHOW STATUS LIKE \"wsrep_cluster_size\"; SHOW STATUS LIKE \"wsrep_ready\"; SHOW STATUS LIKE \"wsrep_local_state_comment\";"' \
    2>/dev/null || true)"
  printf '%s\n' "${STATUS}"
  echo "${STATUS}" | grep -q 'wsrep_cluster_size[[:space:]]*3' \
    || { echo "  FALHA: wsrep_cluster_size diferente de 3."; FAIL=1; }
  echo "${STATUS}" | grep -q 'wsrep_ready[[:space:]]*ON' \
    || { echo "  FALHA: wsrep_ready diferente de ON."; FAIL=1; }
  echo "${STATUS}" | grep -q 'wsrep_local_state_comment[[:space:]]*Synced' \
    || { echo "  FALHA: no nao esta Synced."; FAIL=1; }
else
  echo "FALHA: nenhum pod do banco encontrado."
  FAIL=1
fi

echo
if [ "${FAIL}" -ne 0 ]; then
  echo "RESULTADO: ha falhas nas verificacoes acima."
  exit 1
fi
echo "RESULTADO: cluster saudavel e dentro do esperado."
