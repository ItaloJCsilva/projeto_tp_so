> **Arquivo histórico.** Esta versão usava scripts e manifestos removidos. Para instalar e apresentar a loja hoje, siga o [README atual](../../README.md).

# Apresentação da loja no Kubernetes

No campus, use três máquinas físicas separadas, ou uma VM em modo bridge em cada máquina. Prepare também um cliente na mesma rede, fora dos três servidores. Ele continua medindo a disponibilidade quando o professor desliga qualquer máquina. Use apenas dados fictícios na rede de demonstração, pois o VIP serve HTTP.

## Preparação do cluster

1. Defina IPs fixos e reserve dois endereços livres fora do DHCP. Nos exemplos, `192.168.1.100:6443` é o endpoint administrativo do k3s e `http://192.168.1.240/` é o único endereço da loja. Ajuste IPs e interface à rede do campus.
2. Siga a Etapa 3 (ETAPA3_CLUSTER.md), seções 4.1 a 4.4, na ordem. Prepare os hosts, inicialize o primeiro servidor com etcd, configure o kube-vip e faça os dois joins como servidores com o mesmo token. Rode o teste `smoke-web` e valide os nós antes de publicar a loja.
3. Prepare o `.env` local conforme a Etapa 4 (ETAPA4_BANCO.md). Escolha valores próprios para as senhas e a chave JWT de pelo menos 32 bytes. Mantenha o arquivo fora do Git. Na máquina com acesso administrativo ao cluster, execute na raiz do repositório, com Bash e kubectl configurado para o k3s.

```bash
kubectl get nodes -o wide
bash scripts/install-mysql-operator.sh
bash scripts/deploy-mysql-cluster.sh
bash scripts/migrate-schema.sh
bash scripts/validate-mysql-cluster.sh
```

Prossiga com três servidores Ready, três instâncias ONLINE e os Routers prontos. Em cluster já montado, confira a validação antes de repetir qualquer instalação.

## Etapa 5

### Construir e distribuir as imagens

Em uma máquina com Docker, internet e a mesma arquitetura dos servidores, rode o build antes de ir ao campus.

```bash
bash scripts/images.sh
```

Copie `loja-imagens.tar` para cada servidor, por exemplo com `scp loja-imagens.tar usuario@192.168.1.11:~/`. Repita para os IPs dos nós 2 e 3. Em **cada servidor k3s**, importe as duas imagens no containerd do k3s. O comando abaixo usa o socket explicitamente para evitar o containerd de outro runtime.

```bash
sudo ctr --address /run/k3s/containerd/containerd.sock -n k8s.io images import ~/loja-imagens.tar
sudo ctr --address /run/k3s/containerd/containerd.sock -n k8s.io images ls -q | grep loja-
```

Confira `loja-backend:apresentacao` e `loja-frontend:apresentacao`. Com `imagePullPolicy: Never`, a aplicação depende dessas imagens locais. Pré-carregue também as imagens da infraestrutura e do MySQL ou garanta acesso aos respectivos registries durante a recomposição.

### Implantar a loja

De volta à máquina com kubectl, execute uma vez para todo o cluster.

```bash
bash scripts/deploy.sh
```

O script ajusta o Deployment CoreDNS do k3s em `kube-system` com um patch de distribuição (k8s/etapa5/coredns-patch.yaml). Ele primeiro escala o DNS para três réplicas e depois impõe uma por nó. Sem DNS, os Routers e o backend podem perder os nomes dos serviços na queda de um servidor. Após atualizar o k3s ou reiniciar todos os servidores, confirme a distribuição. Se o k3s tiver restaurado o padrão, reaplique `bash scripts/dns.sh`.

O script reutiliza `lojadb-app` para acessar o banco. No primeiro deploy ele cria `loja-auth` com `JWT_SECRET`, `ADMIN_EMAIL` e `ADMIN_PASSWORD` do ambiente ou do arquivo local. Na ausência dos valores, gera chave e senha com OpenSSL e usa `admin@loja.com`. As réplicas compartilham a chave de assinatura. Reaplicar o script preserva o Secret e a conta administrativa já criada.

O Job do catálogo (k8s/etapa5/catalogo.yaml) usa o usuário da loja e executa o data.sql (back/demo/src/main/resources/data.sql) pelo Router. Os IDs fixos e o INSERT IGNORE preservam o estoque existente. Em uma instalação nova, espere 30 produtos. O Spring inicia com a carga SQL desativada e valida o schema.

Os Deployments do backend (k8s/etapa5/backend.yaml) e do frontend (k8s/etapa5/frontend.yaml) exigem anti-afinidade por hostname. Cada um pede três réplicas e admite no máximo uma por nó. Com um nó desligado, uma substituta pode ficar Pending. As outras duas continuam atendendo. A atualização troca um pod por vez, sem exigir um quarto servidor. Se reconstruir as imagens com a mesma tag, reimporte nos três servidores e execute `kubectl -n lojadb rollout restart deploy/backend deploy/frontend` seguido de `kubectl -n lojadb rollout status deploy/backend` e `kubectl -n lojadb rollout status deploy/frontend`.

## Etapa 6

```bash
export APP_VIP=192.168.1.240
bash scripts/publish.sh
```

O script verifica as três réplicas, valida o Service (k8s/etapa6/vip.yaml) no servidor e libera o único endereço do pool removendo o Service de teste `etapa3/smoke-web`. Depois aplica o LoadBalancer do frontend. Não reaplique o teste de fumaça enquanto a loja usar o pool. Para conferir a implantação sem fazer alterações, rode `bash scripts/validate.sh`.

```text
Cliente → VIP da loja:80 → Nginx local → Angular
                               └─ /api/ → backend:8080 → lojadb:3306
                                                        └─ Router → MySQL primário
                                                                     ├─ secundário
                                                                     └─ secundário
```

O kube-vip anuncia o IP por ARP. A eleição escolhe outro anunciante se o atual cair. Com `externalTrafficPolicy: Local`, o nó que recebe tráfego externo usa seu frontend local. O backend e o MySQL usam Services internos. A sonda de prontidão do Spring consulta o banco e a de atividade independe dele. Durante a eleição do primário, a API pode ficar temporariamente indisponível mesmo com a página Angular respondendo.

Os Services kube-dns, backend e lojadb usam `trafficDistribution: PreferSameNode` no k3s da Etapa 3. Essa preferência reduz as tentativas de acessar o nó desligado enquanto os EndpointSlices ainda estão sendo atualizados. Outros endpoints continuam elegíveis quando a réplica local fica indisponível. A validação confere a configuração dos três Services. Se o operador recriar o Service lojadb, reaplique a Etapa 5.

## Etapa 7

### Resultados do laboratório em 18/12/2026

Em cada ensaio final o cliente chamou `http://172.30.0.240/` uma vez por segundo, de 0 a 60 s. A última amostra retornou HTTP 200 nos três testes. Com o nó ainda desligado, a API autenticou o cliente original, recuperou o mesmo perfil e confirmou a criação e a leitura de um segundo cliente.

| Nó desligado e registro | Função antes da queda | Falhas na raiz | ID preservado | Novo ID |
|---|---|---:|---:|---:|
| k3s-node1 (evidence/etapa7/node1.txt) | Anunciante do VIP e primário MySQL | 6/61 | 55 | 103 |
| k3s-node2 (evidence/etapa7/node2.txt) | Anunciante do VIP | 6/61 | 106 | 107 |
| k3s-node3 (evidence/etapa7/node3.txt) | Primário MySQL | 0/61 | 104 | 105 |

Após o último religamento, a validação da recomposição (evidence/etapa7/recomposicao.txt) confirmou as três réplicas de cada componente. A consulta direta aos membros MySQL (evidence/etapa7/replicas.txt) encontrou os mesmos 12 pares de ID e e-mail nos três servidores, incluindo os cadastros dos ensaios preliminares.

Os horários correspondem ao início das requisições. Como elas podem se sobrepor, uma resposta rápida pode aparecer antes de uma anterior que atingiu o timeout. O cálculo usa a ordem de envio. A coluna de falhas mede apenas a página. O login e as gravações foram testados separadamente depois da amostra de 60 s. A API pode demorar mais para voltar do que a página.

Nos ensaios preliminares, o login retornou HTTP 504 após a queda do único CoreDNS (evidence/etapa7/antes-do-ajuste-dns.txt) e também com DNS replicado antes do ajuste de tráfego (evidence/etapa7/antes-dns-local.txt). Esses registros contêm a saída padrão até o religamento. A tabela considera apenas as execuções com o DNS distribuído e a preferência por endpoints locais. Repita no campus para medir a rede real.

### Demonstração ao vivo

1. Mostre os nós, a coluna NODE dos pods, o IP do frontend e o primário. Abra o catálogo pelo VIP no navegador do cliente.

```bash
kubectl get nodes -o wide
kubectl -n lojadb get pods -o wide -L mysql.oracle.com/cluster-role
kubectl -n lojadb get svc,innodbcluster,lease
```

2. No cliente externo, com Python 3.9+ e curl, execute o ensaio. Ele cria uma conta fictícia pela API da loja, faz login e lê o perfil. Mostre o ID e o e-mail. O monitor inicia enquanto o professor escolhe o nó.

```bash
python3 -u scripts/ensaio.py --vip 192.168.1.240
```

3. Quando o professor desligar a máquina ou retirar o cabo, pressione Enter. Mantenha a máquina desligada até o fim do teste. O cliente agenda uma requisição por segundo à raiz, com timeout de 2 s. Cada linha indica horário e status. `000` significa que a requisição falhou. A amostra de 60 s precisa devolver HTTP 200 e o HTML da loja.
4. Mostre o login e a leitura do mesmo perfil após a queda, seguidos de um segundo cadastro com HTTP 201 e da leitura do novo ID. O teste só informa sucesso após essas verificações. A conta é persistida em MySQL. Cada execução cria dois clientes de demonstração e mantém os dados para conferência.
5. Religue o nó e acompanhe `kubectl -n lojadb get pods -o wide -w`. Aguarde o retorno das três instâncias ONLINE. Execute a validação da Etapa 6 antes de testar outra máquina. Dois servidores mantêm a maioria do etcd e do grupo MySQL. Desligar dois ao mesmo tempo compromete o quórum.

### Conferir os cadastros em cada réplica

Depois da recomposição, execute na máquina com kubectl.

```bash
bash scripts/replicas.sh
```

O Job de leitura (k8s/etapa7/verificar-dados.yaml) acessa o DNS de cada membro diretamente, sem o Router. Ele compara os IDs e e-mails das contas de teste, em ordem de ID, e retorna erro se os resultados divergirem ou estiverem vazios. Confira os dois IDs mostrados no terminal do cliente. Esse teste cobre as contas do ensaio. A validação do grupo e dos volumes está na Etapa 4.

## Ensaio local no Docker

Execute em Bash ou Git Bash com Docker Desktop em modo Linux. Os três contêineres k3s compartilham o mesmo host. Use esta seção para preparação e testes funcionais.

- Laboratório novo, sem os contêineres da Etapa 3 ou 4, execute `bash scripts/lab-mysql.sh up`.
- Laboratório existente e parado, use `docker start k3s-lab-client k3s-lab-node1 k3s-lab-node2 k3s-lab-node3`. O comando `up` da Etapa 3 recria o laboratório. Verifique `bash scripts/lab-mysql.sh status` e aguarde a recuperação.

```bash
export LAB=1
bash scripts/images.sh
bash scripts/deploy.sh
bash scripts/publish.sh
python scripts/ensaio.py --lab 3
# Aguarde a recomposição antes de repetir com --lab 1 ou --lab 2
bash scripts/validate.sh
bash scripts/replicas.sh
unset LAB
```

O cliente `k3s-lab-client` acessa o VIP interno da rede Docker. Para consultar o catálogo a partir do Windows, use `docker exec k3s-lab-client curl -fsS http://172.30.0.240/api/categorias`. O endereço da bridge pode ser inacessível pelo navegador do host. A opção `--lab` desliga somente o contêiner escolhido e tenta religá-lo ao final, inclusive se a verificação falhar. Se interromper o terminal, confira `docker ps -a` e retome o nó antes do próximo teste.

### Diagnóstico

| Sintoma | Verificação |
|---|---|
| ErrImageNeverPull | Confira as duas tags no namespace k8s.io do nó indicado por `kubectl -n lojadb get pods -o wide`. |
| VIP pendente | Confira `kubectl get svc -A`, o intervalo reservado, o lease do frontend e a interface de rede. O IP esperado em APP_VIP precisa coincidir com o pool da Etapa 3. |
| Página abre, API falha | Veja `kubectl -n lojadb logs deploy/backend --tail=40`, o estado do InnoDB Cluster e os endpoints de backend e lojadb. |
| Falha do Job | Confira `kubectl -n lojadb logs job/loja-catalogo`, o schema e o usuário criado pela Etapa 4. |
| Todos os MySQL OFFLINE após parar o Docker inteiro | Confira se os três servidores estão acessíveis e use o procedimento de recuperação abaixo. Não apague volumes. |

### Recuperação de uma parada total no laboratório

Este procedimento é exclusivo para o grupo inteiro OFFLINE depois de reiniciar o Docker. Na queda de um nó, aguarde a eleição normal. Confirme que os três contêineres e os três pods MySQL voltaram e que o operador ainda indica OFFLINE. Em Git Bash, consulte a simulação primeiro.

```bash
export MSYS_NO_PATHCONV=1
dbkubectl() { docker exec -i k3s-lab-node1 kubectl -n lojadb "$@"; }
dbkubectl get pods,innodbcluster
check_mysql_group() {
  { dbkubectl get secret lojadb-root -o jsonpath='{.data.rootPassword}' | base64 -d; echo; } |
    dbkubectl exec -i lojadb-2 -c sidecar -- mysqlsh --py --passwords-from-stdin \
      -h lojadb-2.lojadb-instances.lojadb.svc.cluster.local -u root -p -e "$1"
}
check_mysql_group 'dba.reboot_cluster_from_complete_outage("lojadb", {"dryRun":True})'
```

Prossiga apenas se o MySQL Shell identificar os três membros OFFLINE e concluir a simulação sem conflitos de transações ou problemas de conectividade. Se houver divergência, pare para investigar. Não force a recuperação. O MySQL Shell pode propor outro membro mais atualizado como ponto de partida.

```bash
check_mysql_group 'dba.reboot_cluster_from_complete_outage("lojadb")'
dbkubectl get innodbcluster
dbkubectl rollout status deploy/lojadb-router --timeout=360s
```

Aguarde três instâncias ONLINE e os três Routers prontos antes de continuar. A restauração do grupo preserva os PVCs existentes.
