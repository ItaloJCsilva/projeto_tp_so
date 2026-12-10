# Teste de carga e resiliência (k6 + Kubernetes)

Este guia cobre o teste de carga do catálogo e os quatro experimentos de resiliência no Minikube.

> **Atenção:** este roteiro precisa de Docker e Kubernetes/Minikube funcionando.
> No ambiente onde estes arquivos foram gerados, Docker e Kubernetes não estão disponíveis;
> por isso os experimentos **não foram executados** e a tabela de resultados está em branco.
> Execute os passos em uma máquina com Minikube.

## Arquivos envolvidos

| Arquivo | Função |
|---|---|
| `k8s/05-hpa.yaml` | HorizontalPodAutoscaler do backend: 2 a 6 réplicas, alvo de 50% de CPU |
| `loadtest/teste.js` | Script k6 com os estágios de carga, endpoints e thresholds |
| `loadtest/README.md` | Este roteiro |

## O que o teste faz

O script `loadtest/teste.js` executa três requisições públicas, alternando entre elas a cada iteração:

| Endpoint | Objetivo |
|---|---|
| `GET /api/produtos?categoria=N&page=0&size=12` | Simula navegação por categoria (N aleatório entre 1 e 5) |
| `GET /api/produtos?busca=rtx` | Simula busca por nome |
| `GET /api/teste/cpu` | Consome CPU de propósito para acionar o HPA |

Cada usuário virtual faz uma requisição e dorme 1 segundo. A cada iteração, o próximo endpoint do rodízio é usado.

### Estágios

| Estágio | Duração | Usuários virtuais |
|---|---|---|
| Rampa de subida | 30 s | 0 → 50 |
| Rampa de subida | 1 min | 50 → 200 |
| Rampa de descida | 30 s | 200 → 0 |

Duração total: **2 minutos**.

### Thresholds

| Métrica | Limite |
|---|---|
| `http_req_failed` | `rate < 0.05` (menos de 5% de falhas) |
| `http_req_duration` | `p(95) < 2000 ms` |

Se um threshold falhar, o k6 encerra com código diferente de zero. Isso é esperado em cenários de caos e saturação; o importante é registrar os números.

## 1. Pré-requisitos

- Cluster Minikube no ar com a aplicação já implantada (`k8s/` aplicado).
- `kubectl` configurado no contexto `minikube`.
- `metrics-server` habilitado (necessário para o HPA).
- k6 instalado.
- Acesso ao frontend pelo `minikube service` ou por `port-forward`.
- Banco com os dados de exemplo (5 categorias e 30 produtos), criados pelo `data.sql` do backend.

Confira o cluster:

```bash
kubectl config use-context minikube
kubectl get nodes
kubectl get pods
```

Confira se o backend está saudável:

```bash
kubectl get pods -l app=backend
kubectl get svc backend
kubectl get svc frontend
```

## 2. Habilitar o metrics-server

O HPA depende das métricas de CPU:

```bash
minikube addons enable metrics-server
```

Aguarde o pod ficar `Running`:

```bash
kubectl get pods -n kube-system -l k8s-app=metrics-server -w
```

Valide:

```bash
kubectl top nodes
kubectl top pods -l app=backend
```

Se `kubectl top` retornar erro, aguarde cerca de 1 minuto e tente novamente.

## 3. Instalar o k6

### Windows

```powershell
winget install k6 --source winget
```

Alternativas:

```powershell
choco install k6
# ou
scoop install k6
```

### macOS

```bash
brew install k6
```

### Linux

```bash
sudo snap install k6
```

Para outras formas de instalação, consulte a documentação oficial:
<https://grafana.com/docs/k6/latest/set-up/install-k6/>.

Confirme a instalação:

```bash
k6 version
```

## 4. Aplicar o HPA

Se a aplicação já foi implantada, aplique somente o HPA:

```bash
kubectl apply -f k8s/05-hpa.yaml
```

Se ainda não aplicou os manifestos:

```bash
kubectl apply -f k8s/
```

Acompanhe o HPA:

```bash
kubectl get hpa -w
```

A saída deve ser parecida com:

```text
NAME          REFERENCE            TARGETS         MINPODS   MAXPODS   REPLICAS   AGE
backend-hpa   Deployment/backend   cpu: 8%/50%     2         6         2          30s
```

> O HPA usa o **CPU request** do backend (`200m` no `03-backend.yaml`).
> 50% de `200m` = `100m` de CPU média por pod. Não é 50% do limite (`500m`).

Confira os detalhes:

```bash
kubectl describe hpa backend-hpa
kubectl get pods -l app=backend
```

Se `TARGETS` ficar `<unknown>`, veja a seção [Troubleshooting](#9-troubleshooting).

## 5. Descobrir a URL base (`BASE_URL`)

O script exige a variável de ambiente `BASE_URL`. Ela deve apontar para o frontend, porque o Nginx do frontend faz o proxy de `/api` para o backend.

### Git Bash / WSL / Linux / macOS

```bash
export BASE_URL=$(minikube service frontend --url)
echo "$BASE_URL"
```

Teste antes de rodar o k6:

```bash
curl -s "$BASE_URL/api/produtos?page=0&size=1"
```

### PowerShell

```powershell
$env:BASE_URL = (minikube service frontend --url)
$env:BASE_URL
Invoke-RestMethod "$env:BASE_URL/api/produtos?page=0&size=1"
```

### Alternativa com port-forward

Se o `minikube service` não funcionar no seu ambiente, use um túnel local em um terminal separado:

```bash
kubectl port-forward svc/frontend 8081:80
```

E rode o teste apontando para o túnel:

```bash
BASE_URL=http://localhost:8081 k6 run loadtest/teste.js
```

No PowerShell:

```powershell
$env:BASE_URL = "http://localhost:8081"
k6 run .\loadtest\teste.js
```

> O terminal do `port-forward` precisa continuar aberto durante todo o teste.

## 6. Rodar o teste de carga

Com `BASE_URL` definida:

```bash
k6 run loadtest/teste.js
```

Ou em uma única linha:

```bash
BASE_URL=$(minikube service frontend --url) k6 run loadtest/teste.js
```

No PowerShell:

```powershell
$env:BASE_URL = (minikube service frontend --url)
k6 run .\loadtest\teste.js
```

Durante o teste, acompanhe o HPA e os pods em outros terminais:

```bash
kubectl get hpa -w
kubectl get pods -l app=backend -w
kubectl top pods -l app=backend
```

Ao final, o k6 mostra um resumo parecido com:

```text
http_req_duration..............: avg=... min=... med=... max=... p(90)=... p(95)=...
http_req_failed................: 0.00%  ✓ 0  ✗ ...
http_reqs......................: ... ...
vus_max........................: 200
```

Anote:

- **p(95)** de `http_req_duration` em milissegundos;
- **rate** de `http_req_failed` em percentual;
- número máximo de réplicas visto em `kubectl get hpa` ou `kubectl get pods`;
- tempo de recuperação de cada experimento.

## 7. Experimentos de resiliência

Execute os experimentos **com o HPA estável em 2 réplicas** e espere o cluster voltar ao normal entre um experimento e outro. Se o teste de carga acabou de terminar, aguarde a descida para 2 réplicas.

### a) Autoescalonamento

**Objetivo:** observar o HPA aumentando as réplicas do backend durante o pico de carga.

Abra três terminais.

Terminal 1 — acompanhar o HPA:

```bash
kubectl get hpa -w
```

Terminal 2 — acompanhar os pods:

```bash
kubectl get pods -w
```

Terminal 3 — executar o k6:

```bash
export BASE_URL=$(minikube service frontend --url)
k6 run loadtest/teste.js
```

**O que observar:**

- a coluna `TARGETS` do HPA sobe (por exemplo, de `cpu: 8%/50%` para `cpu: 150%/50%`);
- a coluna `REPLICAS` sobe de 2 até no máximo 6;
- novos pods passam por `ContainerCreating`, `Running` e `1/1 READY`;
- `kubectl top pods -l app=backend` mostra o consumo de CPU por pod;
- depois do teste, o HPA reduz gradualmente para 2 réplicas (a janela de descida é de 60 s).

Se o teste terminar antes de todos os pods ficarem `READY`, rode o k6 novamente para dar tempo de observar o pico.

Anote o **maior número de réplicas** atingido e o **p95** do k6.

### b) Auto-recuperação de um pod

**Objetivo:** remover um pod do backend durante o teste e verificar que o site continua respondendo.

Mantenha o k6 rodando no Terminal 1:

```bash
export BASE_URL=$(minikube service frontend --url)
k6 run loadtest/teste.js
```

No Terminal 2, escolha e remova um pod:

```bash
kubectl get pods -l app=backend
POD=$(kubectl get pods -l app=backend -o jsonpath='{.items[0].metadata.name}')
echo "Pod removido: $POD"
kubectl delete pod "$POD"
kubectl get pods -l app=backend -w
```

No Terminal 3, monitore a disponibilidade do catálogo:

```bash
export BASE_URL=$(minikube service frontend --url)
while true; do
  curl -s -o /dev/null -w "%{http_code} %{time_total}s\n" \
    "$BASE_URL/api/produtos?page=0&size=1"
  sleep 1
done
```

**O que observar:**

- o outro pod do backend continua atendendo as requisições;
- podem aparecer poucas respostas `502`/`503` durante a atualização dos endpoints do Service;
- o pod removido é recriado e volta a `1/1 READY`;
- o k6 deve continuar com taxa de erro baixa, pois há outra réplica disponível.

Meça o tempo entre o `kubectl delete` e o novo pod ficar `1/1 READY` (use o relógio ou os timestamps do `kubectl get pods`). Anote também o p95 e a taxa de erro do k6.

No PowerShell, o comando de remoção e acompanhamento é:

```powershell
$pod = (kubectl get pods -l app=backend -o jsonpath='{.items[0].metadata.name}')
kubectl delete pod $pod
kubectl get pods -l app=backend -w
```

### c) Caos total: remover todos os pods do backend

**Objetivo:** derrubar todas as réplicas ao mesmo tempo e medir o tempo de recuperação.

Opcionalmente, mantenha o k6 rodando para registrar os erros durante a indisponibilidade:

```bash
export BASE_URL=$(minikube service frontend --url)
k6 run loadtest/teste.js
```

Em outro terminal, remova todos os pods do backend e acompanhe:

```bash
kubectl delete pods -l app=backend
kubectl get pods -l app=backend -w
```

Monitore o site:

```bash
export BASE_URL=$(minikube service frontend --url)
while true; do
  curl -s -o /dev/null -w "%{http_code} %{time_total}s\n" \
    "$BASE_URL/api/produtos?page=0&size=1"
  sleep 1
done
```

**O que observar:**

- o Service fica temporariamente sem endpoints;
- o Nginx do frontend responde `502`/`503` enquanto não há backend pronto;
- o Deployment recria os pods automaticamente;
- o catálogo volta a responder quando pelo menos um pod fica `READY`.

Para medir o tempo até o Deployment ficar pronto:

```bash
INICIO=$(date +%s)
kubectl delete pods -l app=backend
sleep 2
kubectl rollout status deployment/backend --timeout=180s
FIM=$(date +%s)
echo "Tempo até o rollout ficar pronto: $((FIM - INICIO))s"
```

Confirme que o catálogo voltou:

```bash
export BASE_URL=$(minikube service frontend --url)
until curl -fsS "$BASE_URL/api/produtos?page=0&size=1" >/dev/null; do
  sleep 2
done
echo "Catálogo voltou a responder"
```

> Este é o experimento mais severo. É normal o k6 estourar o threshold de erro e o p95 subir bastante. Registre os números reais.

No PowerShell, para medir o tempo:

```powershell
$inicio = Get-Date
kubectl delete pods -l app=backend
kubectl rollout status deployment/backend --timeout=180s
$fim = Get-Date
"Tempo até o rollout ficar pronto: {0:N0}s" -f ($fim - $inicio).TotalSeconds
```

### d) Queda do banco de dados

**Objetivo:** remover o pod do MySQL e verificar o comportamento do backend, a recuperação automática e a persistência dos dados no PVC.

Antes de derrubar o banco, registre a quantidade de produtos:

```bash
export BASE_URL=$(minikube service frontend --url)
curl -s "$BASE_URL/api/produtos?page=0&size=1" | jq '.totalElements'
```

Se não tiver `jq`, use a resposta completa e anote o campo `totalElements`:

```bash
curl -s "$BASE_URL/api/produtos?page=0&size=1"
```

Remova o pod do MySQL:

```bash
kubectl delete pod -l app=mysql
kubectl get pods -l app=mysql -w
```

**O que observar no backend:**

```bash
kubectl logs -f -l app=backend --tail=100 --prefix=true --max-log-requests=6
```

- erros de conexão do HikariCP/MySQL nos logs;
- a readiness `/actuator/health` fica `DOWN`, então os pods do backend saem dos endpoints do Service;
- dependendo do tempo de indisponibilidade, a liveness pode reiniciar pods do backend;
- o frontend responde `502`/`503` enquanto não há backend saudável.

Acompanhe os endpoints e o site:

```bash
kubectl get pods -l app=backend -w
kubectl get endpoints backend -w
curl -i "$BASE_URL/api/produtos?page=0&size=1"
```

O Deployment do MySQL usa `strategy: Recreate` e o PVC `mysql-data`. O MySQL é recriado e reutiliza o mesmo volume.

Aguarde a recuperação:

```bash
# O Deployment do MySQL recria o pod e reutiliza o PVC.
sleep 2
kubectl rollout status deployment/mysql --timeout=180s
kubectl rollout status deployment/backend --timeout=180s
until curl -fsS "$BASE_URL/api/produtos?page=0&size=1" >/dev/null; do
  sleep 2
done
echo "Catálogo voltou a responder"
```

Meça o tempo entre o `kubectl delete` e a primeira resposta `200` do catálogo. Anote o p95 e a taxa de erro do k6, se ele estiver rodando.

Confirme a persistência dos dados:

```bash
curl -s "$BASE_URL/api/produtos?page=0&size=1" | jq '.totalElements'
kubectl get pvc mysql-data
```

O número de produtos deve ser o mesmo de antes da queda. O PVC deve continuar `Bound`.

Para conferir direto no MySQL:

```bash
kubectl exec deployment/mysql -- sh -c \
  'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -N -e "SELECT COUNT(*) FROM lojadb.produto;"'
```

## 8. Tabela de resultados

Preencha após cada execução. Para o p95 e a taxa de erro, use o resumo do k6. Para as réplicas, use o maior valor observado em `kubectl get hpa`/`kubectl get pods`. Para o tempo de recuperação, use o cronômetro ou os comandos de tempo acima.

| Experimento | Réplicas máx. do backend | p95 (ms) | Taxa de erro (%) | Tempo de recuperação (s) | Observações |
|---|---:|---:|---:|---:|---|
| 0) Baseline (sem falhas) |  |  |  | — | Referência |
| a) Autoescalonamento |  |  |  | — |  |
| b) Auto-recuperação (1 pod) |  |  |  |  |  |
| c) Caos total (todos os pods) |  |  |  |  |  |
| d) Queda do MySQL |  |  |  |  |  |

## 9. Troubleshooting

### O HPA mostra `TARGETS: <unknown>`

O metrics-server não está pronto ou não está instalado:

```bash
minikube addons enable metrics-server
kubectl get pods -n kube-system -l k8s-app=metrics-server
kubectl top nodes
```

Aguarde cerca de 1 minuto e consulte novamente:

```bash
kubectl get hpa backend-hpa
kubectl describe hpa backend-hpa
```

### O HPA não aumenta as réplicas

- Confirme que o teste está gerando carga: `kubectl top pods -l app=backend`.
- Lembre que o alvo é 50% do **request** de CPU (`200m`), ou seja, `100m` por pod.
- Confirme que o `/api/teste/cpu` está respondendo: `curl -i "$BASE_URL/api/teste/cpu"`.
- Veja os eventos do HPA: `kubectl describe hpa backend-hpa`.

### O k6 retorna `connection refused` ou 404 em todas as requisições

- Confirme a URL: `echo "$BASE_URL"` e `curl -i "$BASE_URL/api/produtos?page=0&size=1"`.
- Se estiver usando `port-forward`, mantenha o terminal aberto.
- Confirme que o frontend está no ar: `kubectl get pods -l app=frontend`.

### Respostas `502`/`503` durante os experimentos

É esperado quando não há backend saudável ou quando o MySQL está fora. O Nginx do frontend retorna erro enquanto os endpoints do Service estão vazios ou o backend está `DOWN`.

### O p95 passa de 2000 ms

O endpoint `/api/teste/cpu` consome CPU de propósito e o backend tem limite de `500m` por pod. Com 200 usuários virtuais, a saturação é esperada. Verifique:

```bash
kubectl get hpa backend-hpa
kubectl top pods -l app=backend
kubectl describe deployment backend
```

Se o HPA já estiver em 6 réplicas, o limite do cluster foi atingido. Registre o resultado como evidência de saturação.

### Pods em `Pending`

Pode faltar CPU/memória no Minikube:

```bash
kubectl describe pod <nome-do-pod>
kubectl top nodes
```

Aumente os recursos do cluster, se necessário:

```bash
minikube stop
minikube start --cpus=4 --memory=6144
```

### O backend não volta depois da queda do MySQL

Confirme o PVC e os logs:

```bash
kubectl get pvc mysql-data
kubectl get pods -l app=mysql
kubectl logs deployment/mysql --tail=100
kubectl logs deployment/backend --tail=100
```

O `init.sql` só roda quando o volume está vazio; em um PVC existente os dados são preservados.

## 10. Limpeza

Remover apenas o HPA:

```bash
kubectl delete -f k8s/05-hpa.yaml
```

Remover todos os recursos do projeto (inclui o PVC e os dados):

```bash
kubectl delete -f k8s/
```

## Limitações do experimento

- O teste é sintético e usa um endpoint que queima CPU de propósito; os números variam conforme CPU, memória e disco da máquina.
- O cluster Minikube compartilha recursos com o host; os resultados não representam produção.
- O token JWT e o carrinho não são exercitados pelo k6; o foco é o catálogo público e a pressão de CPU.
- O MySQL usa uma única réplica com PVC `ReadWriteOnce`; não há alta disponibilidade de banco neste MVP.
