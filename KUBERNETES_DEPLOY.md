# Deploy no Kubernetes (Minikube)

Guia passo a passo para subir o e-commerce no Minikube usando os manifestos da pasta `k8s/`.

## Recursos criados

| Arquivo | Recursos |
|---|---|
| `00-secret.yaml` | Secret `loja-secret` (senhas do MySQL, JWT e ADMIN) |
| `01-configmap.yaml` | ConfigMap `loja-config` (DB_URL, DB_USER, MYSQL_DATABASE, ADMIN_EMAIL) |
| `02-mysql.yaml` | ConfigMap `mysql-init`, PVC `mysql-data` (1Gi), Deployment `mysql`, Service `mysql` |
| `03-backend.yaml` | Deployment `backend` (2 réplicas), Service `backend` (ClusterIP:8080) |
| `04-frontend.yaml` | Deployment `frontend` (2 réplicas), Service `frontend` (NodePort:30080) |
| `05-hpa.yaml` | HorizontalPodAutoscaler `backend-hpa` (2 a 6 réplicas, alvo de 50% de CPU) |

Imagens usadas (construídas localmente): `loja-backend:1.0` e `loja-frontend:1.0`.

---

## Pré-requisitos

- Docker Desktop em execução.
- `minikube` e `kubectl` instalados.
- Pelo menos ~6 GB de RAM livres para o cluster.
- Executar os comandos a partir da **raiz do repositório** (`projeto_tp_so/`).

---

## 1. Subir o cluster

```bash
minikube start --driver=docker --cpus=4 --memory=6144 --disk-size=20g
```

- `6144` = 6 GiB de RAM (suficiente para MySQL + 2 backends + 2 frontends).
- Se já existir um cluster criado com menos recursos, remova e recrie:

```bash
minikube delete
minikube start --driver=docker --cpus=4 --memory=6144 --disk-size=20g
```

Confirme que o cluster está no ar:

```bash
kubectl config use-context minikube
kubectl get nodes
```

---

## 2. Habilitar o metrics-server

Necessário para o HPA do backend (`kubectl top` e métricas de CPU/memória):

```bash
minikube addons enable metrics-server
```

Acompanhe até o pod ficar `Running` (pode levar ~1 minuto):

```bash
kubectl get pods -n kube-system -l k8s-app=metrics-server -w
```

Valide depois com:

```bash
kubectl top nodes
```

---

## 3. Construir as imagens dentro do Minikube

O Kubernetes do Minikube **não enxerga** as imagens construídas no Docker do host.
Aponte o cliente Docker para o daemon do Minikube **no terminal atual** e construa lá:

### Git Bash / WSL / Linux / macOS

```bash
eval $(minikube docker-env)
```

### PowerShell

```powershell
& minikube -p minikube docker-env --shell powershell | Invoke-Expression
```

### Prompt de Comando (CMD)

```bat
@FOR /f "tokens=*" %i IN ('minikube -p minikube docker-env --shell cmd') DO @%i
```

Confirme que o terminal está apontando para o daemon do Minikube (deve imprimir `minikube`):

```bash
docker info --format '{{.Name}}'
```

Agora construa as duas imagens (os caminhos correspondem às pastas atuais do repositório; ajuste se você renomear para `back/` e `front/`):

```bash
docker build -t loja-backend:1.0 ./back/demo
docker build -t loja-frontend:1.0 ./frontend
```

Verifique:

```bash
docker images | grep loja
```

> ⚠️ O `eval $(minikube docker-env)` vale **somente para o terminal atual**.
> Ao abrir outro terminal ou reiniciar o Minikube, repita o passo antes de rebuildar.

### Alternativa (runtime `containerd`)

O runtime padrão do Minikube atual é o `containerd`. O fluxo com `docker-env` é o mais rápido e normalmente funciona, mas se os pods não encontrarem as imagens, construa direto no runtime do cluster (pode ser executado em qualquer terminal):

```bash
minikube image build -t loja-backend:1.0 ./back/demo
minikube image build -t loja-frontend:1.0 ./frontend
```

Ou, se as imagens já foram construídas no Docker do host:

```bash
minikube image load loja-backend:1.0
minikube image load loja-frontend:1.0
```

---

## 4. Aplicar os manifestos

```bash
kubectl apply -f k8s/
```

O comando aplica na ordem dos nomes: Secret e ConfigMaps primeiro, depois MySQL, backend, frontend e HPA. Confira o HPA com `kubectl get hpa backend-hpa`; as métricas só aparecem quando o metrics-server estiver pronto.

Acompanhe a criação:

```bash
kubectl get pods -w
```

Saída esperada (após alguns minutos):

```text
NAME                        READY   STATUS    RESTARTS   AGE
mysql-xxxxxxxxx-xxxxx       1/1     Running   0          2m
backend-xxxxxxxxx-xxxxx     1/1     Running   0          90s
backend-xxxxxxxxx-xxxxx     1/1     Running   0          90s
frontend-xxxxxxxxx-xxxxx    1/1     Running   0          90s
frontend-xxxxxxxxx-xxxxx    1/1     Running   0          90s
```

Verificações úteis:

```bash
kubectl get pvc
kubectl get svc
kubectl get hpa backend-hpa
kubectl rollout status deployment/mysql
kubectl rollout status deployment/backend
kubectl rollout status deployment/frontend
```

> O backend tem um `initContainer` que espera o MySQL na porta 3306 antes de iniciar.
> O MySQL executa o `init.sql` (ConfigMap `mysql-init`) **somente na primeira inicialização do volume**.

---

## 5. Acompanhar logs e diagnosticar

```bash
# Logs em tempo real
kubectl logs -f deployment/backend
kubectl logs -f deployment/mysql
kubectl logs -f deployment/frontend

# Logs de todas as réplicas do backend
kubectl logs -l app=backend --tail=100 --prefix=true

# Logs da execução anterior (útil em CrashLoopBackOff)
kubectl logs deployment/backend --previous

# Detalhes e eventos do pod
kubectl describe pod <nome-do-pod>

# Eventos recentes do cluster
kubectl get events --sort-by=.metadata.creationTimestamp
```

---

## 6. Acessar o site

### Opção A — URL do Minikube (recomendado)

```bash
minikube service frontend --url
```

Copie a URL exibida (algo como `http://127.0.0.1:xxxxx`) e abra no navegador.

Para abrir direto no navegador padrão:

```bash
minikube service frontend
```

> No driver `docker` (Windows/macOS), o IP interno do Minikube normalmente não é acessível
> pelo host. Por isso use `minikube service` em vez de tentar `http://<ip>:30080`.

### Opção B — port-forward

```bash
kubectl port-forward svc/frontend 8081:80
```

Acesse: <http://localhost:8081>

### Acesso direto ao backend (opcional)

```bash
kubectl port-forward svc/backend 8080:8080
```

```bash
curl http://localhost:8080/actuator/health
```

### Acesso ao MySQL (opcional)

```bash
kubectl port-forward svc/mysql 3307:3306
```

```bash
mysql -h 127.0.0.1 -P 3307 -u loja -p lojadb
```

### Credenciais do ADMIN (desenvolvimento)

Criadas no primeiro start do backend a partir do ConfigMap/Secret:

- E-mail: `admin@loja.com` (ConfigMap `loja-config` → `ADMIN_EMAIL`)
- Senha: `admin-minikube-123` (Secret `loja-secret` → `ADMIN_PASSWORD`)

> Troque os valores do `00-secret.yaml` antes de aplicar em qualquer ambiente real.

---

## 7. Rebuild após alterar o código

Backend:

```bash
eval $(minikube docker-env)
docker build -t loja-backend:1.0 ./back/demo
kubectl rollout restart deployment/backend
kubectl rollout status deployment/backend
```

Frontend:

```bash
eval $(minikube docker-env)
docker build -t loja-frontend:1.0 ./frontend
kubectl rollout restart deployment/frontend
kubectl rollout status deployment/frontend
```

> Como os manifestos usam `imagePullPolicy: IfNotPresent` e a tag fixa `:1.0`,
> o cluster usa a imagem local. Após rebuildar, o `rollout restart` garante que os pods
> existentes sejam recriados com a nova imagem.

---

## 8. Troubleshooting

### 8.1 `ImagePullBackOff` / `ErrImagePull`

Sintoma: pods ficam em `ImagePullBackOff` ou `ErrImagePull`.

Diagnóstico:

```bash
kubectl describe pod <nome-do-pod>
# veja a seção Events, no final
```

Causas mais comuns:

1. **A imagem não existe no runtime do Minikube.**
   ```bash
   minikube image ls | grep loja
   docker images | grep loja
   ```
   Se não aparecer, refaça o passo 3. Confirme também:
   ```bash
   docker info --format '{{.Name}}'   # deve imprimir "minikube"
   ```
   Se estiver vazio, você construiu a imagem no Docker do host. Corrija com:
   ```bash
   eval $(minikube docker-env)
   docker build -t loja-backend:1.0 ./back/demo
   docker build -t loja-frontend:1.0 ./frontend
   ```
   Ou carregue as imagens do host:
   ```bash
   minikube image load loja-backend:1.0
   minikube image load loja-frontend:1.0
   ```

2. **Tag diferente da usada no manifesto.** Os manifestos esperam exatamente
   `loja-backend:1.0` e `loja-frontend:1.0`.

3. **`imagePullPolicy: Always`.** Os manifestos já usam `IfNotPresent`; mantenha assim.

4. **Runtime `containerd`.** Use a alternativa com `minikube image build` (passo 3).

Depois de corrigir, recrie os pods:

```bash
kubectl rollout restart deployment/backend
kubectl rollout restart deployment/frontend
```

---

### 8.2 `CrashLoopBackOff`

```bash
kubectl logs deployment/backend --previous
kubectl logs deployment/mysql --previous
kubectl describe pod <nome-do-pod>
```

Causas comuns no backend:

1. **`JWT_SECRET` com menos de 32 bytes** — o `JwtService` lança `IllegalStateException` no startup.
   Verifique o tamanho:
   ```bash
   kubectl get secret loja-secret -o jsonpath="{.data.JWT_SECRET}" | base64 -d | wc -c
   ```
   Gere um novo segredo (48 bytes em base64):
   ```bash
   openssl rand -base64 48
   ```
   Atualize o `00-secret.yaml` e reaplique:
   ```bash
   kubectl apply -f k8s/00-secret.yaml
   kubectl rollout restart deployment/backend
   ```
   Ou crie o Secret via CLI (sem deixar valor no arquivo):
   ```bash
   kubectl create secret generic loja-secret \
     --from-literal=MYSQL_ROOT_PASSWORD='root-minikube-123' \
     --from-literal=DB_PASS='loja-minikube-123' \
     --from-literal=JWT_SECRET="$(openssl rand -base64 48)" \
     --from-literal=ADMIN_PASSWORD='admin-minikube-123' \
     --dry-run=client -o yaml | kubectl apply -f -
   kubectl rollout restart deployment/backend
   ```

2. **Schema não existe / PVC reaproveitado** — erro do Hibernate do tipo
   `Schema-validation: missing table [produto]`.
   O `init.sql` só roda quando o volume está vazio. Para recriar o banco (⚠️ apaga os dados):
   ```bash
   kubectl scale deployment/mysql --replicas=0
   kubectl delete pvc mysql-data
   kubectl apply -f k8s/02-mysql.yaml
   ```
   Se o banco já está de pé e você só quer aplicar o schema manualmente:
   ```bash
   kubectl exec -i deployment/mysql -- sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD"' < database/scripts/init.sql
   kubectl rollout restart deployment/backend
   ```

3. **`OOMKilled` (exit code 137)** — o limite de memória do backend (512Mi) foi excedido.
   Veja `Last State: Terminated / Reason: OOMKilled` no `kubectl describe`.
   Aumente `resources.limits.memory` no `03-backend.yaml` (ex.: `768Mi`) e reaplique:
   ```bash
   kubectl apply -f k8s/03-backend.yaml
   ```

4. **Senha errada do banco** — veja a seção 8.3.

---

### 8.3 Backend sem conexão com o MySQL

Sintomas nos logs do backend:

```text
Communications link failure
Access denied for user 'loja'@'...'
Schema-validation: missing table [...]
```

Verifique o MySQL:

```bash
kubectl get pods -l app=mysql
kubectl get endpoints mysql        # deve listar <IP>:3306
kubectl logs deployment/mysql
```

Se `endpoints mysql` estiver vazio, o pod do MySQL não está `Ready` (veja logs/probe).
Se o pod está `Running`, teste a rede a partir de outro pod:

```bash
kubectl run netcheck --rm -it --image=busybox:1.36 --restart=Never -- nc -zv mysql 3306
```

Confira as variáveis que o backend recebeu:

```bash
kubectl exec deployment/backend -- sh -c 'printenv | grep -E "^(DB_URL|DB_USER|ADMIN_EMAIL)="'
```

Compare a senha do Secret com a do banco:

```bash
kubectl get secret loja-secret -o jsonpath="{.data.DB_PASS}" | base64 -d
```

Causas comuns:

- **Senha do Secret não corresponde à senha inicial do MySQL.**
  O MySQL só usa `MYSQL_PASSWORD` na primeira inicialização do volume.
  Se você alterou o Secret depois, o usuário do banco continua com a senha antiga.
  Opções: recriar o PVC (seção 8.2) ou alterar a senha no MySQL:
  ```bash
  kubectl exec -it deployment/mysql -- mysql -uroot -p
  # dentro do MySQL:
  ALTER USER 'loja'@'%' IDENTIFIED BY 'loja-minikube-123';
  FLUSH PRIVILEGES;
  ```
  (a senha do root é `MYSQL_ROOT_PASSWORD` do Secret)

- **`Public Key Retrieval is not allowed`** — adicione parâmetros ao `DB_URL`:
  ```bash
  kubectl edit configmap loja-config
  # DB_URL: jdbc:mysql://mysql:3306/lojadb?createDatabaseIfNotExist=true&allowPublicKeyRetrieval=true&useSSL=false
  kubectl rollout restart deployment/backend
  ```

- **MySQL ainda inicializando** — o `initContainer` `wait-for-mysql` segura o backend;
  acompanhe com `kubectl logs deployment/mysql`.

---

### 8.4 Pods em `Pending` / PVC `Pending`

```bash
kubectl get pvc
kubectl describe pvc mysql-data
```

No Minikube a StorageClass padrão (`standard`) deve provisionar o volume automaticamente.
Se o PVC estiver `Pending`, verifique os eventos e se o addon `storage-provisioner` está ativo:

```bash
minikube addons list
kubectl get pods -n kube-system
```

---

### 8.5 `NodePort` não abre no navegador

No driver `docker` (Windows/macOS), `http://localhost:30080` normalmente **não funciona**.
Use o túnel do Minikube:

```bash
minikube service frontend --url
```

ou o port-forward:

```bash
kubectl port-forward svc/frontend 8081:80
```

---

### 8.6 Probes falhando

- Backend: readiness/liveness usam `/actuator/health`. Se o MySQL estiver fora,
  o health fica `DOWN` e o pod sai dos endpoints (readiness) ou reinicia (liveness).
  Resolva a conexão com o banco primeiro.
- MySQL: a readiness usa `mysqladmin ping`; verifique os logs do MySQL.
- Frontend: a readiness acessa `/` na porta 80; verifique `kubectl logs deployment/frontend`.

---

## 9. Limpeza

Remover apenas os recursos do projeto:

```bash
kubectl delete -f k8s/
```

> Isso também remove o PVC `mysql-data` e, portanto, os dados do banco.

Parar o cluster (mantém o estado):

```bash
minikube stop
```

Apagar o cluster e todas as imagens/volumes:

```bash
minikube delete
```

---

## Observações

- Os valores em `00-secret.yaml` são **somente para desenvolvimento local**.
  Em produção use SealedSecrets/External Secrets e nunca versione segredos reais.
- O `JWT_SECRET` precisa ter no mínimo 32 bytes.
- O HPA do backend está em `k8s/05-hpa.yaml` (2 a 6 réplicas, alvo de 50% de CPU).
  O roteiro completo de teste de carga e resiliência está em [loadtest/README.md](loadtest/README.md).
- O MySQL usa `strategy: Recreate` porque o PVC é `ReadWriteOnce` (evita dois pods disputando o mesmo volume).
