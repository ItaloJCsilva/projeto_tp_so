> **Arquivo histórico.** Esta versão usava scripts e manifestos removidos. Para instalar e apresentar a loja hoje, siga o [README atual](../../README.md).

# Etapa 4 — Banco de dados MySQL InnoDB Cluster (MySQL Operator, 3 instâncias e 3 Routers)

Este guia entrega o banco de dados da aplicação na **Etapa 4** sobre o cluster k3s HA da Etapa 3:

- **MySQL Operator for Kubernetes** `26.10.0-2.3.2` (Oracle) instalado no namespace `mysql-operator`;
- **InnoDBCluster `lojadb`** com **3 instâncias MySQL** (`lojadb-0`, `lojadb-1`, `lojadb-2`) e **3 MySQL Routers** (`lojadb-router-*`), com **um pod de cada tipo por nó** (anti-affinity obrigatória + topology spread);
- **Persistência**: um PVC de `5Gi` por instância (`datadir-lojadb-0/1/2`) usando a StorageClass `local-path` do k3s;
- **Credenciais em Kubernetes Secrets**: `lojadb-root` (root do cluster) e `lojadb-app` (usuário da aplicação), sem senhas em texto plano versionadas no repositório;
- **Migração do schema** de `database/scripts/init.sql` para o cluster através do MySQL Router (5 tabelas: `categoria`, `item_pedido`, `pedido`, `produto`, `usuario`);
- **Teste de failover**: desligar o nó que hospeda o PRIMARY, gravar um novo registro via Router com o nó fora e religar o nó, confirmando eleição de novo PRIMARY, replicação e persistência dos dados.

> **Escopo:** esta etapa entrega o banco replicado, a migração do schema e os testes de HA. Os manifestos do backend/frontend e a exposição externa do sistema continuam nas etapas seguintes; a seção 8 traz a integração recomendada para o backend.

---

## 1. Arquitetura e decisões

```text
                           cluster k3s HA da Etapa 3 (3 nós)
        +--------------------------+  +--------------------------+  +--------------------------+
        | k3s-node1                |  | k3s-node2                |  | k3s-node3                |
        | 192.168.1.11             |  | 192.168.1.12             |  | 192.168.1.13             |
        |                          |  |                          |  |                          |
        |  lojadb-1 (MySQL)        |  |  lojadb-0 (MySQL)        |  |  lojadb-2 (MySQL)        |
        |  lojadb-router-*         |  |  lojadb-router-*         |  |  lojadb-router-*         |
        |  PVC datadir-lojadb-1    |  |  PVC datadir-lojadb-0    |  |  PVC datadir-lojadb-2    |
        +------------+-------------+  +------------+-------------+  +------------+-------------+
                     |                             |                             |
                     +-------------- Service ClusterIP lojadb (3306 -> 6446) ---+
                                    (Kubernetes Service interno)
                                             |
                              +--------------+--------------+
                              |     MySQL Router (3 pods)   |
                              | mysql-rw  (6446) -> PRIMARY |
                              | mysql-ro  (6447) -> réplicas|
                              +-----------------------------+

   Namespace mysql-operator: Deployment mysql-operator (1 réplica) + CRDs
   Namespace lojadb: InnoDBCluster lojadb, StatefulSet lojadb, Deployment lojadb-router,
                     PVCs, Secrets e Service lojadb (ClusterIP)
```

### Decisões principais

| Decisão | Motivo |
|---|---|
| **MySQL Operator `26.10.0-2.3.2`** e **MySQL/Router `26.10.0`** fixados | Versões verificadas no registry `container-registry.oracle.com`; os manifestos oficiais do Operator foram vendorizados em `k8s/etapa4/operator/` para instalação reproduzível e sem depender de URL externa de manifesto. |
| **3 instâncias + 3 Routers, um por nó** | Atende ao requisito de HA: tolera a queda de um nó mantendo 2/3 instâncias ONLINE (quórum do Group Replication) e 2/3 Routers atendendo; a anti-affinity obrigatória (`topologyKey: kubernetes.io/hostname`) e o `topologySpreadConstraints` impedem dois pods do mesmo componente no mesmo nó. |
| **`tlsUseSelfSigned: true`** | O Operator gera certificados TLS self-signed para MySQL e Router sem exigir CA externa; clientes usam `--ssl-mode=PREFERRED` (ou `sslMode=PREFERRED` no JDBC). Em produção, substitua por certificados gerenciados. |
| **PVC template de `5Gi` por instância** | O `datadirVolumeClaimTemplate` do StatefulSet cria `datadir-lojadb-N`; no laboratório e nas VMs da Etapa 3 a StorageClass padrão `local-path` (k3s) provisiona volumes locais no nó onde o pod roda. |
| **Service `lojadb` apenas `ClusterIP`** | **Não cria um novo VIP externo**: preserva o VIP único de acesso ao sistema (`APP_VIP`) da Etapa 3. O acesso do backend é interno pelo DNS `lojadb.lojadb.svc.cluster.local:3306`; depuração externa pontual pode usar `kubectl port-forward`. |
| **Schema via Job + ConfigMap** | `database/scripts/init.sql` é a fonte única do schema: o script `migrate-schema.sh` gera o ConfigMap `lojadb-schema` a partir do arquivo e executa o Job `lojadb-schema-init`, que aplica o SQL pelo Router (`mysql-rw`) e cria/atualiza o usuário da aplicação com `GRANT ALL` restrito a `lojadb.*`. |
| **Usuário da aplicação (app) x root** | O usuário definido em `MYSQL_USER` (padrão `loja`) tem privilégios apenas no schema `lojadb` (usado pelo Job, validação e testes de escrita/leitura). Consultas administrativas em `performance_schema.replication_group_members` usam o usuário root do Secret `lojadb-root`, pois o usuário da aplicação não tem privilégio nessa tabela. |
| **Senhas fora do Git** | `.env` é ignorado pelo Git; `k8s/etapa4/01-secrets.yaml.example` contém apenas placeholders. `deploy-mysql-cluster.sh` lê `.env`/ambiente, reutiliza Secrets já existentes e, se necessário, gera senhas aleatórias. |
| **Recursos contidos** | Limites de memória: MySQL `1536Mi`, sidecar `256Mi` e Router `256Mi` por pod, adequados a VMs de 4 GiB por nó (e ao laboratório Docker de 8 GiB). |

### Versões fixadas

| Componente | Versão / imagem |
|---|---|
| MySQL Operator | `container-registry.oracle.com/mysql/community-operator:26.10.0-2.3.2` |
| CRDs do Operator | `innodbclusters.mysql.oracle.com`, `mysqlbackups.mysql.oracle.com`, `mysqlclustersetfailovers.mysql.oracle.com` (vendorizadas) |
| MySQL Server | `container-registry.oracle.com/mysql/community-server:26.10.0` (edition `community`) |
| MySQL Router | `container-registry.oracle.com/mysql/community-router:26.10.0` |
| Imagem dos pods cliente dos testes | `container-registry.oracle.com/mysql/community-server:26.10.0` (contém o cliente `mysql`) |
| Cluster k3s (Etapa 3) | `v1.37.4+k3s1` (Kubernetes `v1.37.4`, containerd `2.3.8-k3s1`) |
| StorageClass | `local-path` (padrão do k3s), PVCs `5Gi`, `ReadWriteOnce` |
| Namespace do banco | `lojadb` |
| Nome do InnoDBCluster / StatefulSet / Service | `lojadb` |

### Dimensionamento

| Item | Valor por nó | Total (3 nós) |
|---|---|---|
| Pod MySQL (`mysql` + `sidecar`) | até `1536Mi` + `256Mi` de limite; requisições `512Mi` + `64Mi` | ~0,5 GiB de requisição de RAM; ~1,75 GiB de limite |
| MySQL Router | requisição `64Mi`; limite `256Mi` | ~0,2 GiB de requisição de RAM |
| Volume persistente | `5Gi` por instância | `15Gi` |
| Operator (namespace `mysql-operator`) | 1 pod em um dos nós (~250Mi de limite) | — |

> O preflight da Etapa 3 valida 2 vCPU, 4 GiB de RAM e ~30 GiB de disco por VM. O banco cabe com folga nas 3 VMs; para produção, aumente os limites conforme a carga.

---

## 2. Arquivos entregues

```text
ETAPA4_BANCO.md                              # este guia
k8s/etapa4/
  00-namespace.yaml                          # namespace lojadb com labels
  01-secrets.yaml.example                    # exemplo (placeholders) de lojadb-root e lojadb-app; NÃO aplicar direto
  innodbcluster.yaml                         # CR InnoDBCluster: 3 instâncias, 3 routers, PVC 5Gi, anti-affinity, ClusterIP
  schema-init-job.yaml                       # Job de migração do schema + criação do usuário da aplicação via Router
  operator/
    deploy-crds.yaml                         # CRDs oficiais do MySQL Operator 26.10.0-2.3.2 (vendorizados)
    deploy-operator.yaml                     # RBAC + Deployment do MySQL Operator no namespace mysql-operator (vendorizado)
scripts/
  lib-loja.sh                                     # defaults, helpers de kubectl, pods cliente, conexões Router/instância
  install-mysql-operator.sh                  # instala CRDs e Deployment do Operator e aguarda 1/1
  deploy-mysql-cluster.sh                    # cria/atualiza Secrets, namespace e InnoDBCluster; aguarda ONLINE 3/3 e Routers 3/3
  migrate-schema.sh                          # gera ConfigMap a partir de database/scripts/init.sql e executa o Job de schema
  validate-mysql-cluster.sh                  # validação completa (Operator, cluster, pods, PVCs, Secrets, Service, schema, replicação)
  test-primary-failover.sh                   # teste automatizado: descobre o PRIMARY, desliga o nó, grava dado, religa e valida
  lab-mysql.sh                              # laboratório Docker funcional (up/status/migrate/validate/failover/down)
database/scripts/init.sql                    # schema existente do projeto (fonte da migração)
evidence/etapa4/
  validacao-mysql-cluster.txt                # saída completa da validação após o failover
  migracao-schema.txt                        # logs do Job de migração do schema
  failover-primario.txt                      # saída completa do teste de queda do nó do PRIMARY
  status-final.txt                           # estado final do laboratório (pods, PVCs, Services, Secrets)
```

Os scripts da Etapa 4 são **idempotentes** e funcionam tanto no cluster real de 3 VMs quanto no laboratório Docker (seção 6). Eles leem `KUBECONFIG` do ambiente (ou `/etc/rancher/k3s/k3s.yaml` quando rodam em um nó k3s) e aceitam sobrescritas como `KUBECTL`, `NAMESPACE`, `CLUSTER_NAME`, `MYSQL_VERSION`, `CLIENT_IMAGE` e variáveis de conexão.

---

## 3. Pré-requisitos

1. **Cluster da Etapa 3 saudável** nas 3 VMs/máquinas (`kubectl get nodes` com 3 nós `Ready`, kube-vip ativo e API VIP acessível). O kubeconfig de administrador deve apontar para `https://<API_VIP>:6443` (ex.: `~/.kube/config` na estação de administração, ou `/etc/rancher/k3s/k3s.yaml` em um dos nós).
2. **StorageClass `local-path`** disponível como padrão (k3s já traz). Confira com `kubectl get storageclass`.
3. **Acesso à internet/registry** para baixar as imagens `container-registry.oracle.com/mysql/community-*` (Operator, Server e Router). Em redes corporativas com proxy, configure o proxy do containerd/k3s ou um registry mirror; as imagens Community são públicas, sem necessidade de login no Oracle Registry.
4. **Espaço em disco** para as imagens (~1,5 GiB por nó, dependendo do cache) e para os PVCs (`5Gi` por instância).
5. **Credenciais** definidas no `.env` da raiz do repositório (não versionado) ou exportadas no ambiente:
   - `MYSQL_ROOT_PASSWORD` — senha do root do InnoDBCluster;
   - `MYSQL_USER` — usuário da aplicação (padrão `loja`);
   - `MYSQL_PASSWORD` — senha do usuário da aplicação.
   Se algum valor não existir, `deploy-mysql-cluster.sh` gera uma senha aleatória e avisa; a senha fica no Secret correspondente. Se os Secrets já existirem no cluster, o script **reutiliza o valor existente** para não quebrar um cluster já inicializado.
6. **Imagens do projeto** não são necessárias nesta etapa (o backend/frontend ficam para as etapas seguintes).

Exemplo de `.env` (nunca versione este arquivo):

```bash
MYSQL_ROOT_PASSWORD=troque-por-uma-senha-forte
MYSQL_USER=loja
MYSQL_PASSWORD=troque-por-outra-senha-forte
```

---

## 4. Passo a passo no cluster real (3 VMs da Etapa 3)

Execute os comandos a partir da raiz do repositório em uma estação de administração com `kubectl` apontando para o cluster (ou em um dos nós, com `KUBECONFIG` configurado). Todos os manifestos são enviados por `stdin` (`kubectl apply -f -`), então não é necessário copiar o repositório para dentro do cluster.

### 4.1. Conferir o cluster da Etapa 3

```bash
kubectl get nodes -o wide
kubectl get storageclass
kubectl -n kube-system get pods -l app.kubernetes.io/name=kube-vip-ds
```

Esperado: 3 nós `Ready` com `control-plane,etcd`, StorageClass `local-path` como default e `kube-vip-ds` 3/3.

### 4.2. Instalar o MySQL Operator

```bash
bash scripts/install-mysql-operator.sh
```

O script aplica os CRDs vendorizados, aguarda `Established` e aplica RBAC/Deployment do Operator no namespace `mysql-operator`, aguardando o Deployment ficar `1/1`. A primeira execução baixa a imagem do Operator em um dos nós.

Conferência:

```bash
kubectl -n mysql-operator get deployment,pods -o wide
kubectl get crd innodbclusters.mysql.oracle.com mysqlbackups.mysql.oracle.com
```

### 4.3. Implantar o InnoDBCluster (`lojadb`)

```bash
bash scripts/deploy-mysql-cluster.sh
```

O script:

1. cria/atualiza o namespace `lojadb`;
2. cria/atualiza os Secrets `lojadb-root` (`rootUser`, `rootHost`, `rootPassword`) e `lojadb-app` (`username`, `password`, `host`), sem imprimir as senhas;
3. aplica `k8s/etapa4/innodbcluster.yaml`;
4. aguarda o `InnoDBCluster` ficar `ONLINE` com `3` instâncias e o Deployment `lojadb-router` ficar `3/3`.

Na primeira execução o Operator baixa as imagens do MySQL Server e do Router em cada nó e inicializa o Group Replication; pode levar vários minutos (no laboratório Docker, com cache frio, o cluster ficou ONLINE cerca de 10 minutos após o início das instâncias). Acompanhe por:

```bash
kubectl -n lojadb get innodbcluster lojadb -o wide -w
kubectl -n lojadb get pods,pvc -o wide
kubectl -n mysql-operator logs deployment/mysql-operator --tail=100
```

Ao final, o esperado é:

- `InnoDBCluster/lojadb` com `STATUS=ONLINE`, `ONLINE=3`, `INSTANCES=3`, `ROUTERS=3`;
- pods `lojadb-0`, `lojadb-1`, `lojadb-2` (`2/2 Running`), um por nó;
- pods `lojadb-router-*` (`1/1 Running`), um por nó;
- PVCs `datadir-lojadb-0/1/2` `Bound` com `5Gi` e StorageClass `local-path`;
- Service `lojadb` do tipo `ClusterIP` (porta `3306` -> `mysql-rw` do Router; porta `3306`/`6446`; `mysql-ro` `6447`; `mysqlx` `33060`/`6448`; `router-rest` `8443`).

### 4.4. Migrar o schema (`database/scripts/init.sql`)

```bash
bash scripts/migrate-schema.sh
```

O script gera o ConfigMap `lojadb-schema` a partir de `database/scripts/init.sql` (incluindo o `CREATE DATABASE lojadb`), recria o Job `lojadb-schema-init` e aguarda concluir. O Job:

- conecta no MySQL Router em `lojadb:3306` como root (Secret `lojadb-root`);
- aplica o `init.sql` no PRIMARY através do `mysql-rw`;
- cria/atualiza o usuário da aplicação (Secret `lojadb-app`) e concede `ALL PRIVILEGES ON lojadb.*` somente nesse schema;
- lista as 5 tabelas e os membros do Group Replication.

O Job pode ser reexecutado com segurança (o `init.sql` usa `CREATE TABLE IF NOT EXISTS` e o usuário é criado com `CREATE USER IF NOT EXISTS` + `ALTER USER` + `GRANT`).

### 4.5. Validar o cluster e o banco

```bash
bash scripts/validate-mysql-cluster.sh
```

A validação confere:

- Operator `1/1`, CRDs `Established`;
- InnoDBCluster `ONLINE` com 3 instâncias e `spec.router.instances=3`;
- StatefulSet `lojadb` 3/3 e 3 pods MySQL `Running/Ready` em 3 nós distintos;
- 3 PVCs `datadir-lojadb-*` `Bound` (5Gi, `local-path`);
- 3 pods Router `Running/Ready` em 3 nós distintos;
- Secrets `lojadb-root`, `lojadb-app` (e os Secrets internos gerados pelo Operator `lojadb-privsecrets` e `lojadb-router`);
- Service `lojadb` com porta `3306` -> `6446` e 3 endpoints (os 3 Routers);
- conexão pelo Router com o usuário da aplicação, 5 tabelas esperadas em `lojadb` (via `SHOW TABLES` e `information_schema`), consulta a `lojadb.categoria` e Group Replication com 3 membros `ONLINE` (1 `PRIMARY` + 2 `SECONDARY`), consultando `performance_schema.replication_group_members` com o root do cluster.

O script retorna código 0 se tudo estiver OK e 1 se qualquer verificação falhar.

### 4.6. Teste de failover: desligar o nó do PRIMARY e gravar um dado

O requisito pede escrever um dado com o nó do primário desligado. O teste automatizado `scripts/test-primary-failover.sh` cobre o roteiro completo:

1. descobre o PRIMARY (`performance_schema.replication_group_members`) e o nó onde está o pod;
2. cria um pod cliente em **outro nó** (excluindo o nó do primário) com as credenciais dos Secrets;
3. grava uma linha de referência na tabela `categoria`;
4. desliga o nó do primário (via `DOWN_CMD`) e aguarda ficar `NotReady`;
5. aguarda a eleição de um novo PRIMARY `ONLINE` (2/3 membros);
6. grava uma **nova linha via Router** (`lojadb:3306` -> `mysql-rw`) com o nó antigo desligado e mostra o id/host que atendeu;
7. prova a replicação consultando diretamente um pod `SECONDARY` pelo IP, sem passar pelo Router;
8. religa o nó (`UP_CMD`), aguarda `Ready` e o cluster voltar `3/3 ONLINE`;
9. confirma que as duas linhas continuam no banco após a recuperação.

#### 4.6.1. Execução manual (desligando/religando a máquina fisicamente ou pelo console)

Sem `DOWN_CMD`/`UP_CMD`, o script para nos pontos de ação e mostra qual nó desligar/religar:

```bash
bash scripts/test-primary-failover.sh
```

Quando aparecer `Desligue o no <nome> (<ip>) agora (ex.: poweroff -f).`, desligue a VM correspondente (console do hipervisor, tomada/botão, `poweroff -f` etc.). Quando aparecer `Religue o no <nome> (<ip>) agora.`, ligue a VM novamente. O script continua automaticamente e termina com `RESULTADO: SUCESSO` (código 0) ou erro (código 1).

Para descobrir o PRIMARY manualmente antes do teste, use um pod cliente temporário ou o próprio script; o comando SQL é:

```sql
SELECT MEMBER_HOST, MEMBER_ROLE, MEMBER_STATE
FROM performance_schema.replication_group_members
ORDER BY MEMBER_HOST;
```

E o mapeamento pod -> nó vem de `kubectl -n lojadb get pods -o wide` (o host do membro, antes do primeiro `.`, é o nome do pod, ex.: `lojadb-0.lojadb-instances.lojadb.svc.cluster.local` -> pod `lojadb-0`).

#### 4.6.2. Execução automatizada (comandos remotos)

`DOWN_CMD` e `UP_CMD` são executados com `sh -c` e recebem as variáveis exportadas `NODE_NAME`, `NODE_IP` e `LAB_CONTAINER` (para o laboratório Docker). Exemplo em VMs com SSH e IP do nó exibido pelo script:

```bash
DOWN_CMD='ssh -o StrictHostKeyChecking=no root@"$NODE_IP" "poweroff -f"' \
UP_CMD='echo "ligue a VM manualmente ou via IPMI/hypervisor"' \
bash scripts/test-primary-failover.sh
```

Se o desligamento for feito por um comando externo (ex.: `virsh destroy`, API do provedor ou `poweroff` manual), deixe `DOWN_CMD` vazio para o script apenas aguardar o nó ficar `NotReady`; o `UP_CMD` pode ser vazio e você religa a VM manualmente quando solicitado. Em laboratório Docker, o `scripts/lab-mysql.sh failover` já configura `docker kill`/`docker start` automaticamente (seção 6).

Variáveis de tempo úteis (todas em segundos): `PRIMARY_TIMEOUT` (padrão 180), `DOWN_TIMEOUT` (300), `RECOVER_TIMEOUT` (480).

> Durante a queda do nó, o pod cliente do teste é criado em outro nó para que a escrita não dependa do nó removido. O primeiro acesso ao Router após a queda pode falhar por alguns segundos até o MySQL Router atualizar a rota para o novo PRIMARY; o script tenta novamente até `PRIMARY_TIMEOUT`/`RECOVER_TIMEOUT`.

---

## 5. Como o schema é migrado e como os dados replicam

- **Fonte única**: `database/scripts/init.sql` é lido por `migrate-schema.sh`, convertido em ConfigMap (`lojadb-schema`) e montado em `/sql/init.sql` no Job `lojadb-schema-init`.
- **Aplicação pelo Router**: o Job conecta em `-h lojadb -P 3306` com o usuário root (Secret `lojadb-root`). O Service `lojadb` encaminha `3306` para `6446/TCP` do Router, que encaminha operações de escrita/leitura ao PRIMARY (`mysql-rw`).
- **Group Replication**: o Operator configura o InnoDB Cluster em modo single-primary; as 3 instâncias (uma por nó) formam quórum 3 e toleram 1 falha (2/3 ONLINE). O MySQL Router expõe `mysql-rw` (PRIMARY), `mysql-ro` (réplicas) e portas administrativas; o Service `lojadb` do Kubernetes é o ponto de entrada estável para a aplicação.
- **Usuário da aplicação**: `lojadb-app` contém `username`, `password` e `host` (`%`). O Job executa `CREATE USER IF NOT EXISTS` / `ALTER USER` / `GRANT ALL PRIVILEGES ON lojadb.*` para esse usuário. Para consultas administrativas de membership, a validação e o teste de failover usam o root do Secret `lojadb-root` (o usuário da aplicação não tem acesso a `performance_schema`).

---

## 6. Laboratório funcional em Docker (sem VMs)

Como no desenvolvimento não houve hipervisor disponível para as 3 VMs literais, esta etapa foi validada de forma funcional em Docker, reutilizando o cluster k3s de 3 nós do laboratório da Etapa 3 (`scripts/lab-cluster.sh`): containers privilegiados `k3s-lab-node1/2/3` rodando a mesma imagem/versão do k3s (`rancher/k3s:v1.37.4-k3s1`) na rede bridge `k3s-lab-net` (`172.30.0.0/24`), com os mesmos manifestos e scripts de instalação/validação/failover usados no cluster real.

```bash
# Sobe o cluster k3s da Etapa 3 (se preciso), instala o Operator, implanta o
# InnoDBCluster (3 MySQL + 3 Routers), migra o schema e roda a validação
bash scripts/lab-mysql.sh up

# Estado do laboratório: containers, nós, Operator, InnoDBCluster, pods, PVCs, Services e Secrets
bash scripts/lab-mysql.sh status

# Reaplica o schema a partir de database/scripts/init.sql
bash scripts/lab-mysql.sh migrate

# Roda a validação completa
bash scripts/lab-mysql.sh validate

# Teste de failover no laboratório: docker kill no container do nó do PRIMARY,
# grava dado via Router, confere no SECUNDÁRIO e religa com docker start
bash scripts/lab-mysql.sh failover

# Remove containers e rede do laboratório (Etapa 3 + Etapa 4)
bash scripts/lab-mysql.sh down
```

Detalhes de implementação do laboratório:

- `lab-mysql.sh` cria um `kubectl` temporário que executa `docker exec` em **qualquer** container `k3s-lab-node*` que ainda esteja rodando (ordem configurável por `LAB_KUBECTL_NODES`). Assim, mesmo quando o nó desligado é o `node1` (que normalmente concentra o kubeconfig), os comandos `kubectl` continuam funcionando pelos outros nós.
- `lab-mysql.sh failover` exporta `LAB_CONTAINER_PREFIX=k3s-lab-` e usa `DOWN_CMD='docker kill "$LAB_CONTAINER"'` / `UP_CMD='docker start "$LAB_CONTAINER"'`; o teste descobre o pod PRIMARY, mapeia para o container correspondente (`k3s-lab-node2`, etc.) e desliga/religa esse container.
- No Git Bash do Windows, os scripts exportam `MSYS_NO_PATHCONV=1` para evitar que caminhos como `/etc/rancher/k3s/k3s.yaml` e `/dev/null` sejam convertidos pelo MSYS ao chamar `docker exec`. Use `docker start k3s-lab-node1 k3s-lab-node2 k3s-lab-node3 k3s-lab-client` se o Docker Desktop reiniciar e os containers aparecerem parados, preservando o estado do laboratório; se rodar `lab-mysql.sh up` com containers parados, o script da Etapa 3 recria o laboratório do zero.

> **Transparência:** o laboratório Docker é funcional (mesmos binários, flags do k3s, manifestos, Operator, Group Replication, PVCs e scripts), mas **não substitui** as 3 máquinas/VM em hosts físicos diferentes em modo bridge exigidas pelo PDF. Antes da apresentação, execute o passo a passo da seção 4 nas 3 VMs reais e repita o teste de failover desligando a máquina do PRIMARY (seção 4.6).

---

## 7. Evidências dos testes realizados (laboratório Docker)

As saídas completas estão em `evidence/etapa4/`:

- `validacao-mysql-cluster.txt` — validação completa executada após o failover;
- `migracao-schema.txt` — saída do Job `lojadb-schema-init`;
- `failover-primario.txt` — execução completa do teste de queda do PRIMARY;
- `status-final.txt` — estado final do laboratório.

### 7.1. Implantação, migração e validação

Resultados observados no laboratório:

- **MySQL Operator** `26.10.0-2.3.2`: Deployment `1/1`, CRDs `innodbclusters.mysql.oracle.com` e `mysqlbackups.mysql.oracle.com` `Established`;
- **InnoDBCluster `lojadb`**: `ONLINE`, `3/3` instâncias, `3` Routers (`spec.router.instances=3`);
- **Instâncias MySQL**: pods `lojadb-0`, `lojadb-1`, `lojadb-2` (`2/2 Running/Ready`), um em cada nó (`k3s-node1`, `k3s-node2`, `k3s-node3`), imagem `container-registry.oracle.com/mysql/community-server:26.10.0`;
- **Routers**: pods `lojadb-router-*` (`1/1 Running/Ready`), um em cada nó, imagem `container-registry.oracle.com/mysql/community-router:26.10.0`;
- **Persistência**: PVCs `datadir-lojadb-0/1/2` `Bound`, `5Gi`, `ReadWriteOnce`, StorageClass `local-path`, com PVs `pvc-1ee68780-...` (nó 2), `pvc-45ec4a6a-...` (nó 1) e `pvc-25743560-...` (nó 3);
- **Secrets**: `lojadb-root`, `lojadb-app`, `lojadb-privsecrets`, `lojadb-router` presentes (e `lojadb-backup` também criado pelo Operator no laboratório);
- **Service `lojadb`**: `ClusterIP` (`10.43.11.12` no laboratório), porta `3306 -> 6446` (`mysql-rw`), com **3 endpoints** (um por Router);
- **Schema**: `migracao-schema.txt` mostra o Job aplicando `init.sql` via Router (`mysql-rw`), criando/atualizando o usuário da aplicação e listando as **5 tabelas** (`categoria`, `item_pedido`, `pedido`, `produto`, `usuario`) e os **3 membros ONLINE** (1 `PRIMARY` + 2 `SECONDARY`);
- **Validação final**: conexão via Router com o usuário da aplicação OK, `SHOW TABLES` e `information_schema` confirmam 5 tabelas em `lojadb`, consulta a `lojadb.categoria` retornou 2 linhas (as linhas do teste de failover), Group Replication com 3 membros `ONLINE` — `lojadb-2` (`PRIMARY`) e `lojadb-0`/`lojadb-1` (`SECONDARY`) — e `RESULTADO: MySQL InnoDB Cluster + Operator saudaveis e dentro do esperado.`

### 7.2. Teste de failover do nó do PRIMARY (`evidence/etapa4/failover-primario.txt`)

Roteiro executado e resultados medidos:

| Etapa | Resultado observado |
|---|---|
| Estado inicial | `lojadb-0` era o `PRIMARY`, rodando no nó `k3s-node2` (`172.30.0.12`); `lojadb-1`/`lojadb-2` eram `SECONDARY` ONLINE |
| Pod cliente | criado no nó `k3s-node3` (fora do nó do primário) |
| Escrita antes da queda | linha `antes-failover-20261217-230847`, `id=1`, gravada via Router |
| Ação de queda | `docker kill k3s-lab-node2` (equivale a desligar abruptamente a VM do nó do primário) |
| Nó `NotReady` | detectado em **17 s** (`k3s-node2` passou a `NotReady`; `node1`/`node3` permaneceram `Ready`) |
| Novo PRIMARY | **`lojadb-2`** no nó `k3s-node3`, ONLINE em **44 s** após o desligamento (27 s após `NotReady`); membros restantes: `lojadb-1` SECONDARY e `lojadb-2` PRIMARY |
| Escrita com o nó fora | linha `depois-failover-20261217-230847`, `id=2`, inserida via Router e atendida por `lojadb-2` (`@@hostname=lojadb-2`, porta `3306`); concluída em **49 s** desde o desligamento |
| Replicação | linha `depois-failover-...` conferida diretamente no pod secundário `lojadb-1` (`10.42.0.18`), sem passar pelo Router (`COUNT=1`) |
| Religa do nó | `docker start k3s-lab-node2`; nó voltou a `Ready` em **22 s** após a escrita |
| Recuperação do cluster | InnoDBCluster voltou a `3/3 ONLINE` com `lojadb-2` como `PRIMARY` e `lojadb-0`/`lojadb-1` como `SECONDARY`; 3 Routers prontos; **129 s** entre o desligamento e a recuperação total |
| Persistência | após a recuperação, as linhas `id=1` e `id=2` continuavam em `lojadb.categoria` via Router; `RESULTADO: SUCESSO` |

Observações: o pod `lojadb-0` retornou no nó `k3s-node2` com o mesmo PVC `datadir-lojadb-0` (`pvc-1ee68780-...`), reingressando no Group Replication como `SECONDARY`; o Router do nó religado foi recriado (`lojadb-router-*`) e voltou a compor os 3 endpoints. Os tempos do laboratório incluem a inicialização do container k3s/MySQL e a espera do Operator; em VMs reais o tempo de detecção depende das flags do k3s da Etapa 3 (`node-monitor-grace-period=20s`) e o tempo de eleição do Group Replication é tipicamente de poucos segundos.

---

## 8. Integração do backend (próximas etapas)

O banco fica acessível apenas dentro do cluster pelo Service `lojadb`:

```text
Host: lojadb.lojadb.svc.cluster.local
Porta: 3306 (Router -> mysql-rw -> PRIMARY)
Banco: lojadb
Usuário/senha: Secret lojadb-app (chaves username / password)
```

No backend Spring Boot (`back/demo/src/main/resources/application-docker.properties`), as variáveis já suportadas são `DB_URL`, `DB_USER` e `DB_PASS`:

```yaml
env:
  - name: DB_URL
    value: "jdbc:mysql://lojadb.lojadb.svc.cluster.local:3306/lojadb?sslMode=PREFERRED&allowPublicKeyRetrieval=true&characterEncoding=UTF-8"
  - name: DB_USER
    valueFrom:
      secretKeyRef:
        name: lojadb-app
        key: username
  - name: DB_PASS
    valueFrom:
      secretKeyRef:
        name: lojadb-app
        key: password
```

Recomendações:

- **Não criar um Service `LoadBalancer`/NodePort para o MySQL**: o acesso externo continua sendo somente o `APP_VIP` da Etapa 3 (frontend/ingress). Para depuração pontual, use `kubectl -n lojadb port-forward svc/lojadb 3306:3306` (tráfego pelo túnel autenticado do kubectl) ou execute um pod cliente temporário.
- Para carregar o seed/`data.sql` do backend no cluster, faça como na migração do schema: um **Job único** (evitando que múltiplas réplicas do backend executem seed simultaneamente); o `application-docker.properties` já prevê `SPRING_SQL_INIT_MODE=never` para o cluster.
- O usuário da aplicação tem `GRANT ALL` somente em `lojadb.*`; para novas migrações de schema, use root via Secret `lojadb-root` e reexecute `migrate-schema.sh`.
- O TLS do Router é self-signed (`tlsUseSelfSigned: true`): em produção, troque por certificados confiáveis e use `sslMode=VERIFY_CA`/`VERIFY_IDENTITY` com truststore adequado.
- Como o Service é `ClusterIP`, o backend deve rodar dentro do cluster (ou usar `port-forward`/VPN) para alcançar `lojadb.lojadb.svc.cluster.local`.

---

## 9. Solução de problemas

| Sintoma | Causa provável / o que verificar |
|---|---|
| Pods do Operator ou MySQL em `ImagePullBackOff`/`ErrImagePull` | Falta de acesso à internet/registry ou proxy não configurado no containerd/k3s. Verifique `kubectl -n mysql-operator describe pod ...` / `kubectl -n lojadb describe pod ...`, o DNS do nó e o proxy do containerd; teste o acesso à `container-registry.oracle.com` a partir de um nó. |
| Pods `lojadb-*` em `Pending` | Anti-affinity obrigatória exige 3 nós disponíveis e com memória suficiente; verifique `kubectl get nodes` e `kubectl -n lojadb describe pod lojadb-N` (eventos de scheduling/recursos). Não remova a anti-affinity para “forçar” o agendamento em produção. |
| `InnoDBCluster` preso em `PENDING`/`INITIALIZING` | Primeira inicialização baixa imagens e cria os PVCs; aguarde e acompanhe `kubectl -n lojadb get ic lojadb -o yaml` e `kubectl -n mysql-operator logs deployment/mysql-operator --tail=200`. Verifique também eventos dos pods e PVCs. |
| PVCs em `Pending` | StorageClass `local-path` ausente/não default ou disco insuficiente. Confira `kubectl get storageclass`, `kubectl -n lojadb get pvc` e `kubectl -n kube-system get pods -l app=local-path-provisioner`. |
| Routers não ficam `Ready` ou Service sem endpoints | Veja `kubectl -n lojadb logs deployment/lojadb-router --tail=100` e `kubectl -n lojadb get endpointslices -l kubernetes.io/service-name=lojadb`. Após um failover, o Deployment do Router pode fazer rollout de um pod; aguarde `3/3`. |
| Job `lojadb-schema-init` falha | Veja `kubectl -n lojadb describe job lojadb-schema-init` e `kubectl -n lojadb logs job/lojadb-schema-init`. Causas comuns: Router ainda sem rota para o PRIMARY, Secret `lojadb-root` divergente do cluster já inicializado ou ConfigMap não gerado (rode `bash scripts/migrate-schema.sh`, que recria o ConfigMap e o Job). |
| `Access denied`/`SELECT command denied ... performance_schema` com usuário da aplicação | Esperado: o usuário de aplicação só tem privilégios em `lojadb.*`. A validação e o teste de failover usam o root do Secret `lojadb-root` para consultar `performance_schema.replication_group_members`; não conceda privilégios extras ao usuário da aplicação sem necessidade. |
| `MYSQL_ROOT_PASSWORD`/`MYSQL_PASSWORD` diferente do Secret existente | O `deploy-mysql-cluster.sh` mantém o valor já existente no cluster (para não quebrar o banco inicializado) e emite aviso. Se precisar efetivamente trocar a senha da aplicação: atualize o Secret `lojadb-app` (ou remova-o com cuidado), rode `migrate-schema.sh` para reaplicar o `ALTER USER`; **não** altere `lojadb-root` de um cluster já inicializado sem seguir o procedimento do Operator. |
| Teste de failover não encontra o PRIMARY ou novo PRIMARY | Confirme o Router respondendo (`validate-mysql-cluster.sh`), o Secret `lojadb-root` atual e que restam 2 nós saudáveis (quórum 2/3). Em caso de timeout, aumente `PRIMARY_TIMEOUT`/`RECOVER_TIMEOUT` e veja `kubectl -n lojadb get pods -o wide` e os logs do Job/Operator. |
| Nó religado não volta `Ready`/instância não reingressa | Verifique o k3s no nó (`systemctl status k3s`/`journalctl -u k3s`) e se o pod voltou no mesmo nó com o PVC local `datadir-lojadb-N` `Bound` (o `local-path` é preso ao nó). Use `RECOVER_TIMEOUT` maior se necessário e nunca delete o PVC durante a recuperação. |
| `lab-mysql.sh` falha ao usar Docker Desktop | Inicie o Docker Desktop e aguarde o engine responder. Se os containers do laboratório aparecerem parados após reinício do Docker Desktop, rode `docker start k3s-lab-node1 k3s-lab-node2 k3s-lab-node3 k3s-lab-client` para retomar o laboratório preservando dados/PVCs; `lab-mysql.sh down` remove tudo para recomeçar do zero. |
| `lab-mysql.sh` mostra `bin_dir: unbound variable` em versões antigas | Corrigido nesta entrega com `trap` entre aspas duplas no `lab-mysql.sh`; use os scripts atualizados do repositório. |

---

## 10. Limitações, segurança e limpeza

### Limitações e observações de produção

- **Laboratório Docker x VMs reais**: as evidências foram coletadas no laboratório Docker funcional (seção 6); para a entrega/apresentação no campus, replique o passo a passo da seção 4 nas 3 VMs em hosts físicos diferentes em modo bridge, conforme a Etapa 3.
- **Armazenamento local**: `local-path` atende ao requisito de volume persistente e aos testes de queda/retorno do nó, mas cada PV fica preso ao nó onde foi criado. Para tolerar perda definitiva de um nó, use uma StorageClass replicada (ex.: Longhorn/Ceph) ou configure backups/restauração.
- **Backups**: os CRDs `MySQLBackup`/`MySQLClusterSetFailover` do Operator estão instalados, mas nenhum agendamento de backup foi configurado/testado nesta etapa; recomenda-se configurar `MySQLBackup` em produção.
- **TLS self-signed**: aceitável para o laboratório; em produção, forneça certificados confiáveis e valide o certificado no cliente.
- **Secrets**: Kubernetes Secrets são apenas base64 por padrão, não criptografia em repouso; proteja o etcd/RBAC e nunca versione `.env` ou `01-secrets.yaml` com senhas reais.
- **Acesso ao banco**: o Service é `ClusterIP` (sem exposição externa/VIP adicional). A aplicação acessa somente dentro do cluster; para administração externa, use `kubectl port-forward` com credenciais fortes e RBAC restrito.
- **Recursos**: os limites foram dimensionados para 3 VMs de 4 GiB; monitore uso de memória/CPU e ajuste em `k8s/etapa4/innodbcluster.yaml` se necessário.

### Limpeza

- **Laboratório Docker (remove Etapa 3 + Etapa 4):**

```bash
bash scripts/lab-mysql.sh down
```

- **Cluster real (destrutivo — apaga banco, PVCs e dados):**

```bash
# 1) Remover o InnoDBCluster (o Operator encerra os pods e libera os PVCs)
kubectl -n lojadb delete innodbcluster lojadb

# 2) Remover o namespace lojadb (inclui PVCs, Secrets, ConfigMap e Job)
kubectl delete namespace lojadb

# 3) Opcional: remover o Operator e os CRDs (faça só se não for usar o Operator em outras etapas)
kubectl delete -f k8s/etapa4/operator/deploy-operator.yaml
kubectl delete -f k8s/etapa4/operator/deploy-crds.yaml
```

> Antes de remover os PVCs em produção, confirme que não existem dados que precisem ser preservados (faça backup). A remoção do namespace `lojadb` apaga os dados das instâncias MySQL.
