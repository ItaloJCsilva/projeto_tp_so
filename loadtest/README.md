# Teste de carga e resiliência (k6 + cluster k3s)

Este roteiro cobre o teste de carga do catálogo com `k6` e os experimentos
de resiliência no cluster Kubernetes de 3 nós descrito em
[../KUBERNETES_DEPLOY.md](../KUBERNETES_DEPLOY.md).

> **Pré-requisito:** o cluster precisa estar no ar, com a aplicação
> implantada e o VIP respondendo (seções 1 a 8 do guia principal). O
> roteiro de queda de máquina e de recuperação do Galera está na seção 9
> daquele guia; aqui ele aparece de forma resumida, com o foco no que
> observar durante a carga.

## Arquivos envolvidos

| Arquivo | Função |
|---|---|
| `k8s/09-hpa.yaml` | HorizontalPodAutoscaler do backend: mínimo 3, máximo 6, alvo de 60% de CPU |
| `loadtest/teste.js` | Script k6 com estágios de carga, endpoints e thresholds |
| `loadtest/README.md` | Este roteiro |

## O que o teste faz

O script `loadtest/teste.js` executa três requisições públicas, alternando
entre elas a cada iteração:

| Endpoint | Objetivo |
|---|---|
| `GET /api/produtos?categoria=N&page=0&size=12` | Navegação por categoria (N aleatório entre 1 e 5) |
| `GET /api/produtos?busca=rtx` | Busca no catálogo |
| `GET /api/teste/cpu` | Consome CPU de propósito para acionar o HPA |

Tudo passa pelo Nginx do frontend (porta 80 do VIP), que faz o proxy
`/api/` para o Service `backend`.

### Estágios

| Estágio | Duração | Usuários virtuais (VUs) |
|---|---|---|
| Rampa inicial | 30 s | 0 -> 50 |
| Rampa principal | 1 min | 50 -> 200 |
| Descida | 30 s | 200 -> 0 |

Duração total: cerca de 2 minutos.

### Thresholds

| Métrica | Limite |
|---|---|
| `http_req_failed` | menos de 5% de requisições com falha |
| `http_req_duration` p(95) | abaixo de 2000 ms |

Os thresholds valem para o teste de carga **sem** falha simulada. Durante
os experimentos de queda de nó, alguma falha transitória pode aparecer; o
que importa é o serviço voltar e o tempo de indisponibilidade ficar dentro
de 60 s (medido pelo `monitor-vip.sh`).

## 1. Pré-requisitos

- Cluster k3s de 3 nós com a aplicação implantada e `validate-ha.sh`
  passando.
- `kubectl` configurado (no node1 ou na máquina de administração).
- `k6` instalado na máquina que vai gerar a carga (de preferência uma
  quarta máquina na mesma rede L2 do cluster; rodar o k6 de dentro de um nó
  também funciona, mas consome CPU do próprio cluster).
- VIP conhecido:

  ```bash
  export VIP=$(kubectl -n loja get svc frontend \
    -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
  echo "http://${VIP}"
  curl -s -o /dev/null -w '%{http_code}\n' "http://${VIP}/"
  ```

  O `curl` deve retornar `200`.

## 2. Instalar o k6

Escolha uma opção para o seu sistema (ou veja
`https://k6.io/docs/get-started/installation/`):

Windows (PowerShell):

```powershell
winget install k6 --source winget
# ou: choco install k6
```

macOS:

```bash
brew install k6
```

Linux (Snap):

```bash
sudo snap install k6
```

Confira:

```bash
k6 version
```

## 3. Conferir o HPA

O HPA já é aplicado pelo `scripts/deploy.sh`:

```bash
kubectl -n loja get hpa
kubectl -n loja describe hpa backend-hpa
```

Valores esperados (de `k8s/09-hpa.yaml`):

- alvo: `Deployment/backend`;
- réplicas: mínimo **3**, máximo **6**;
- métrica: CPU média de **60%** do request (`200m` por pod, então o alvo é
  cerca de `120m` de CPU média por pod);
- scale-up: janela de estabilização de 30 s, até dobrar (100% a cada 60 s);
- scale-down: janela de estabilização de 120 s, no máximo 1 pod por minuto.

O mínimo 3 preserva a regra "uma réplica por nó" mesmo sem carga.

## 4. Rodar o teste de carga

Na raiz do repositório, na máquina com k6, com o VIP exportado:

```bash
BASE_URL="http://${VIP}" k6 run loadtest/teste.js
```

Se o `VIP` não estiver exportado no terminal, passe direto:

```bash
BASE_URL=http://192.168.1.240 k6 run loadtest/teste.js
```

Durante o teste, acompanhe o HPA em outro terminal:

```bash
kubectl -n loja get hpa -w
```

A coluna `TARGETS` deve subir acima de `60%` e a coluna `REPLICAS` deve
aumentar de 3 até 6. Depois que o k6 terminar, o HPA reduz de volta para 3
(leva alguns minutos por causa da janela de scale-down).

Para ver o consumo:

```bash
kubectl top pods -n loja
kubectl -n loja get pods -l app=backend -o wide
```

Os pods extras do backend são distribuídos entre os três nós; com 6
réplicas a distribuição esperada é 2 por nó.

## 5. Experimentos de resiliência

Faça um experimento por vez, com o cluster saudável antes de começar. Em
todos eles, mantenha `kubectl -n loja get pods -o wide` aberto em outro
terminal.

### 5.1 Autoescalonamento do backend (HPA)

1. Em um terminal:

   ```bash
   kubectl -n loja get hpa -w
   ```

2. Em outro, rode o k6:

   ```bash
   BASE_URL="http://${VIP}" k6 run loadtest/teste.js
   ```

3. O que observar:
   - `TARGETS` sobe de valores baixos para algo acima de `60%`;
   - `REPLICAS` vai de `3` para até `6`;
   - `kubectl -n loja get pods -l app=backend -o wide` mostra os pods
     novos distribuídos entre os nós;
   - depois do término, o HPA volta para `3` (pode levar ~2-3 min).

Se o HPA não reagir, veja a seção 7.

### 5.2 Queda de um pod de frontend ou backend

Escolha um pod e apague:

```bash
kubectl -n loja get pods -l app=frontend -o wide
kubectl -n loja delete pod <nome-do-pod>
```

Enquanto o Deployment recria o pod, os outros dois continuam atendendo.
Teste o VIP em loop em outra máquina:

```bash
while true; do
  curl -s -o /dev/null -w '%{http_code} ' "http://${VIP}/"
  sleep 1
done
```

O esperado é praticamente só `200`, com no máximo um erro isolado durante a
troca de endpoint. Repita com um pod de backend e observe a API:

```bash
kubectl -n loja delete pod <nome-do-pod-backend>
curl -s "http://${VIP}/api/produtos?page=0&size=1" | head
```

### 5.3 Queda de um pod do banco

Apague o `db-2` (deixe o `db-0` para o teste de recuperação):

```bash
kubectl -n loja delete pod db-2
kubectl -n loja get pods -l app=db -o wide -w
```

Durante a recriação, o Galera fica com 2 de 3 e continua aceitando escritas.
Confira:

```bash
kubectl -n loja exec db-0 -- mariadb \
  --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
  -e "SHOW STATUS LIKE 'wsrep_cluster_size';"
bash scripts/test-db-write.sh
```

O `wsrep_cluster_size` deve ir para `2` e voltar para `3`; o marcador deve
aparecer nos pods vivos e, quando o `db-2` voltar, nele também.

### 5.4 Queda de uma máquina inteira (teste principal)

Use o **node2 ou node3**, mantendo o node1 para rodar o `kubectl`. Na
máquina externa, inicie o monitor:

```bash
bash scripts/monitor-vip.sh 192.168.1.240 300
```

Em outro terminal, desligue o nó:

```bash
ssh usuario@192.168.1.12 'sudo poweroff'
```

Acompanhe:

```bash
kubectl get nodes -w
kubectl -n loja get pods -o wide
kubectl -n loja exec <db-vivo> -- mariadb \
  --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
  -e "SHOW STATUS LIKE 'wsrep_cluster_size';"
```

O nó fica `NotReady` em ~20-30 s. O Galera continua com 2 de 3 e aceita
escritas:

```bash
bash scripts/test-db-write.sh
curl -s -o /dev/null -w '%{http_code}\n' "http://${VIP}/"
```

Ao final do monitor, o resultado deve ser `dentro do limite` (< 60 s).
Religue o nó e espere o `Ready`; o pod do banco volta pelo PVC e o Galera
retorna a 3. Rode `test-db-write.sh` de novo e confira que o marcador antigo
continua nos três pods. O passo a passo detalhado, incluindo o que fazer se
o nó ficou fora por mais de 5 minutos, está na seção 9.5 do guia principal.

### 5.5 Queda do nó líder do VIP (opcional)

O MetalLB anuncia o VIP a partir de um nó por vez. Descubra o líder pelos
eventos/logs e desligue esse nó com o monitor rodando:

```bash
kubectl -n metallb-system logs ds/speaker --tail=100 | grep -i "announcing\|leader"
```

O VIP deve migrar para outro nó em poucos segundos, sem ultrapassar o
limite de 60 s. Ligue o nó de volta depois do teste.

## 6. Tabela de resultados

Preencha durante a apresentação:

| Experimento | Métrica observada | Esperado | Resultado |
|---|---|---|---|
| Carga k6 sem falhas | `http_req_failed`, p(95) | < 5%, < 2000 ms | |
| HPA sob carga | réplicas do backend | 3 -> 6 -> 3 | |
| Queda de pod frontend | HTTP no VIP | sem queda prolongada | |
| Queda de pod backend | HTTP na API | sem queda prolongada | |
| Queda de pod db-2 | `wsrep_cluster_size` | 3 -> 2 -> 3 | |
| Queda de nó | maior indisponibilidade do VIP | <= 60 s | |
| Queda de nó | escrita no Galera | continua | |
| Nó religado | dados antigos + novos | preservados nos 3 pods | |
| Líder do MetalLB | tempo de troca do VIP | <= 60 s | |

## 7. Solução de problemas

### O HPA mostra `TARGETS: <unknown>`

O metrics-server ainda não coletou métricas. Espere ~1 minuto e confira:

```bash
kubectl -n kube-system get pods -l k8s-app=metrics-server
kubectl top nodes
kubectl top pods -n loja
```

Se o `kubectl top` falhar, veja os logs do metrics-server. O k3s já inclui
esse componente; não é preciso instalar outro.

### O HPA não aumenta as réplicas

- O alvo é 60% do **request** de CPU do backend (`200m`), ou seja, cerca de
  `120m` por pod. Não é 60% do limite (`500m`).
- Confira se a carga está realmente passando por `/api/teste/cpu` (o k6
  alterna entre três endpoints, um deles é o de CPU).
- Veja o evento do HPA:

  ```bash
  kubectl -n loja describe hpa backend-hpa
  ```

- O cluster precisa de CPU disponível nos nós. Com 3 VMs de 2 vCPU, 6
  backends + 3 frontends + 3 bancos podem saturar; o HPA não cria CPU
  física.

### k6 retorna `connection refused`, `404` ou timeout

- `BASE_URL` deve ser `http://<VIP>` (sem `/api` e sem barra no final); o
  script adiciona `/api/...`.
- Teste o VIP da mesma máquina onde o k6 roda:

  ```bash
  curl -v "http://${VIP}/"
  ```

- A máquina do k6 precisa estar na mesma rede L2 do VIP. VPN, Wi-Fi de
  visitantes e Docker/WSL normalmente não alcançam o ARP do MetalLB.
- Se o `curl` funciona mas o k6 não, confira se você exportou a variável
  no mesmo terminal.

### Respostas `502`/`503` durante os experimentos

É o Nginx do frontend recebendo erro do backend. Durante a queda de um nó
ou de um pod do banco, algumas requisições podem falhar até o endpoint ser
removido e o backend voltar a ficar `Ready`. Isso é esperado e deve durar
menos de 60 s. Se persistir:

```bash
kubectl -n loja get endpoints backend
kubectl -n loja get pods -l app=backend
kubectl -n loja logs deployment/backend --tail=100
```

### p(95) acima de 2000 ms

- O cluster de laboratório é pequeno; 200 VUs podem saturar 3 VMs.
- Rode o k6 em uma máquina externa, não dentro de um nó do cluster.
- Reduza os estágios em `loadtest/teste.js` se necessário, mas registre a
  mudança na apresentação.
- Verifique `kubectl top nodes` e `kubectl top pods -n loja` durante o
  teste.

### Pods em `Pending`

```bash
kubectl -n loja describe pod <pod>
kubectl -n loja get nodes
```

Causas comuns: nó `NotReady`, CPU/memória insuficiente, PVC `local-path`
preso a um nó desligado ou `topologySpreadConstraints` sem nó elegível.
Com um nó down, o frontend/backend ainda consegue rodar 2 pods no mesmo nó
(`maxSkew: 1`), mas precisa de recursos livres.

### `monitor-vip.sh` termina com código 2

Significa que a maior indisponibilidade passou de 60 s. Verifique:

- o líder do MetalLB e os logs do speaker;
- se o nó desligado era o único com o VIP (o MetalLB deveria trocar);
- se o Galera perdeu quórum (dois nós down);
- se a rede/L2 tem isolamento ou bloqueio de ARP;
- `kubectl get nodes` e `kubectl -n loja get pods -o wide`.

### `k6: command not found`

Instale conforme a seção 2 ou rode o binário baixado diretamente. No
Windows, abra um terminal novo depois do `winget`/`choco` para atualizar o
`PATH`.

## 8. Limpeza e restauração

Ao terminar os testes:

1. Espere o HPA estabilizar em 3 réplicas (ou force, se necessário):

   ```bash
   kubectl -n loja get hpa
   kubectl -n loja get pods -l app=backend
   ```

2. Se você removeu o HPA com o backend em 6 réplicas, o Deployment fica em
   6. Para voltar ao estado do manifesto:

   ```bash
   kubectl -n loja scale deployment/backend --replicas=3
   ```

3. Se a distribuição de frontend/backend ficou 2+1 depois de um nó voltar:

   ```bash
   kubectl -n loja rollout restart deployment/frontend deployment/backend
   ```

4. A tabela de teste do banco pode ficar (é útil para a apresentação) ou
   ser removida:

   ```bash
   kubectl -n loja exec db-0 -- mariadb \
     --defaults-extra-file=/run/mysqld/.loja-probe.cnf \
     -e "DROP TABLE IF EXISTS lojadb.teste_resiliencia;"
   ```

5. Para desligar o cluster com segurança, siga a seção 10 do
   [KUBERNETES_DEPLOY.md](../KUBERNETES_DEPLOY.md). Não apague o namespace
   nem os PVCs se quiser manter os dados.

## 9. Limitações do experimento

- O cluster roda em 3 VMs/máquinas de laboratório; os números não
  representam produção.
- O MetalLB está em modo L2: apenas um nó anuncia o VIP por vez. O
  balanceamento entre as 3 réplicas de frontend acontece no kube-proxy
  depois que o tráfego entra no nó líder.
- O HPA é baseado em CPU e depende do metrics-server; não há métricas de
  latência ou de fila.
- O banco usa `local-path`: o PVC de cada pod fica preso ao nó. Isso é
  proposital para o laboratório (3 máquinas), mas em produção usaríamos um
  storage replicado ou um operador de banco.
- O teste de carga gera tráfego real no catálogo e no endpoint de CPU;
  execute-o apenas no ambiente do trabalho.
