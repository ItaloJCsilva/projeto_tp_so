#!/usr/bin/env bash
# ============================================================
# Valida a distribuicao das replicas, o VIP e o estado do Galera.
# Rode com o cluster saudavel (tres nos Ready).
# ============================================================
set -euo pipefail

NS="${NAMESPACE:-loja}"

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
  curl -s -o /dev/null -w 'HTTP via VIP: %{http_code}\n' "http://${VIP}/" || true
else
  echo "VIP ainda pendente."
fi

echo
echo "== Galera =="
POD="$(kubectl -n "${NS}" get pod -l app=db -o jsonpath='{.items[0].metadata.name}')"
if [ -n "${POD}" ]; then
  kubectl -n "${NS}" exec "${POD}" -- bash -lc \
    'mariadb --defaults-extra-file=/var/lib/mysql/.my-healthcheck.cnf -N -B \
       -e "SHOW STATUS LIKE \"wsrep_cluster_size\"; SHOW STATUS LIKE \"wsrep_ready\"; SHOW STATUS LIKE \"wsrep_local_state_comment\";"' || true
else
  echo "Nenhum pod do banco encontrado."
fi
