# Deploy Kubernetes HA (k3s + MetalLB + MariaDB Galera)

Guia direto para montar, operar, testar e desligar o e-commerce em um
cluster Kubernetes de alta disponibilidade com **três máquinas**, cada uma
executando **k3s server** (control plane com etcd embutido + worker).

Ao final deste guia você terá:

- 3 control planes com etcd (quórum 2 de 3): o cluster sobrevive à queda de
  qualquer uma das máquinas;
- frontend, backend e banco de dados com **3 réplicas**, uma em cada nó;
- **um único VIP** na rede local, anunciado via MetalLB em modo L2;
- banco **MariaDB 11.8 + Galera** (3 réplicas, replicação síncrona,
  quórum 2 de 3), com os dados preservados após falhas;
- aplicação acessível em `http://<VIP>/` e recuperação automática em menos
  de 60 segundos quando uma máquina é desligada.

> Este guia usa valores de exemplo. Troque os IPs, o VIP e as senhas pelos
> valores da sua rede/laboratório antes de executar.

---

## 1. Arquitetura

```text
                       navegador / k6 / curl
                                 |
                                 v
                  +-------------------------------+
                  |  VIP unico (MetalLB L2)       |
                  |  ex.: 192.168.1.240:80        |
                  +---------------+---------------+
                                  |
             Service "frontend" (LoadBalancer, 3 endpoints)
          +-----------------------+-----------------------+
          v                       v                       v
   +-------------+         +-------------+         +-------------+
   | frontend    |         | frontend    |         | frontend    |
   | (Nginx)     |         | (Nginx)     |         | (Nginx)     |
   | no node1    |         | no node2    |         | no node3    |
   +------+------+         +------+------+         +------+------+
          | proxy /api/           |                       |
          +-----------------------+-----------------------+
                                  v
             Service "backend" (ClusterIP, 3 endpoints)
          +-----------------------+-----------------------+
          v                       v                       v
   +-------------+         +-------------+         +-------------+
   | backend     |         | backend     |         | backend     |
   | Spring Boot |         | Spring Boot |         | Spring Boot |
   | no node1    |         | no node2    |         | no node3    |
   +------+------+         +------+------+         +------+------+
          | JDBC (jdbc:mariadb)   |                       |
          +-----------------------+-----------------------+
                                  v
             Service "db" (ClusterIP, somente pods prontos)
          +-----------------------+-----------------------+
          v                       v                       v
   +-------------+         +-------------+         +-------------+
   | MariaDB     |<------->| MariaDB     |<------->| MariaDB     |
   | Galera db-0 |  sync   | Galera db-1 |  sync   | Galera db-2 |
   | PVC local   |         | PVC local   |         | PVC local   |
   | no node1    |         | no node2    |         | no node3    |
   +-------------+         +-------------+         +-------------+
```

Cada máquina executa:

- `k3s server` com `--cluster-init`/join: control plane, etcd embutido e
  worker no mesmo processo;
- kubelet + kube-proxy + flannel (rede dos pods);
- um pod de cada componente da aplicação;
- um pod do `metallb-speaker` (o líder L2 anuncia o VIP; se ele cair,
  outro speaker assume).

### Por que isso atende aos requisitos

| Requisito | Como é atendido |
|---|---|
| 3 máquinas, cada uma com k3s server | `scripts/k3s-server-1.sh` cria o primeiro server com `--cluster-init`; `scripts/k3s-server-join.sh` entra nos outros dois como server. O etcd fica com 3 membros e quórum 2. |
| 3 réplicas de frontend, backend e banco | `replicas: 3` em `k8s/04-database.yaml`, `k8s/07-backend.yaml` e `k8s/08-frontend.yaml`. O HPA do backend tem mínimo 3. |
| Uma réplica por nó garantida por configuração | Banco: `podAntiAffinity` obrigatória por `kubernetes.io/hostname`. Frontend/backend: `topologySpreadConstraints` com `maxSkew: 1` e `whenUnsatisfiable: DoNotSchedule`. |
| Um único VIP disponível com qualquer máquina desligada | Um único endereço (`/32`) no pool `loja-vip` do MetalLB; apenas o Service `frontend` é `LoadBalancer`. O MetalLB L2 anuncia o VIP por um nó por vez e troca de líder se o nó cair. |
| Banco com 3 réplicas, consistente e preservado após falha | MariaDB Galera com replicação síncrona e quórum 2/3. Cada pod tem PVC `local-path` próprio (retenção `Retain`), então os dados sobrevivem ao restart do pod/nó. |
| Continuar aceitando escritas com uma máquina desligada | Com 2 de 3 nós do Galera o cluster mantém quórum e aceita leitura e escrita. O Service `db` só envia conexões para pods com readiness OK (`Synced`/`Ready`). |
| Instabilidade máxima de 60 s | Réplicas nos 3 nós + PDB `minAvailable: 2`, probes de readiness/liveness separadas, MetalLB L2, Hikari com timeout curto, e k3s com heartbeat de 5 s, `node-monitor-grace-period=20s` e tolerations de 30 s para declarar o nó morto `NotReady` e retirar seus endpoints antes de 60 s. O tempo é medido por `scripts/monitor-vip.sh`. |

### Arquivos Kubernetes

| Arquivo | Conteúdo |
|---|---|
| `k8s/00-namespace.yaml` | Namespace `loja`. |
| `k8s/01-secret.yaml` | Senhas do root, usuário da aplicação, JWT e admin (troque antes do deploy). |
| `k8s/02-configmap.yaml` | `DB_URL` (`jdbc:mariadb`), usuário, banco, admin, pool. |
| `k8s/03-galera-config.yaml` | `galera.cnf`, script de bootstrap `start-galera.sh` e credenciais das probes. |
| `k8s/04-database.yaml` | Services `db-headless`/`db`, StatefulSet `db` (3 réplicas) e PDB. |
| `k8s/05-db-sql-configmap.yaml` | SQL de schema/seed gerado por `scripts/render-db-sql-configmap.js` (não edite à mão). |
| `k8s/06-db-init-job.yaml` | Job `db-init`: aplica `init.sql` e `data.sql` uma única vez. |
| `k8s/07-backend.yaml` | Deployment `backend` (3 réplicas), initContainer de schema, Service e PDB. |
| `k8s/08-frontend.yaml` | Deployment `frontend` (3 réplicas), Service `LoadBalancer` (VIP) e PDB. |
| `k8s/09-hpa.yaml` | HPA do backend: mínimo 3, máximo 6, alvo de 60% de CPU. |
| `k8s/metallb/ipaddresspool.yaml` | Pool com o ÚNICO VIP (troque o IP de exemplo). |
| `k8s/metallb/l2advertisement.yaml` | Anúncio L2 do pool. |

Scripts de apoio:

| Script | Para que serve |
|---|---|
| `scripts/k3s-server-1.sh` | Instala o primeiro k3s server (`--cluster-init`). |
| `scripts/k3s-server-join.sh` | Entra como k3s server nos nós 2 e 3. |
| `scripts/build-images.sh` | Builda backend/frontend, baixa MariaDB e gera `loja-images.tar`. |
| `scripts/import-images.sh` | Importa o tar no containerd do k3s (rodar como root nos 3 nós). |
| `scripts/deploy.sh` | Aplica os manifestos na ordem e espera tudo ficar saudável. |
| `scripts/validate-ha.sh` | Confere distribuição das réplicas, VIP, Galera e HPA. |
| `scripts/monitor-vip.sh` | Mede indisponibilidades do VIP a partir de uma máquina externa. |
| `scripts/test-db-write.sh` | Grava e lê um marcador em todos os pods do Galera. |
| `scripts/render-db-sql-configmap.js` | Regenera `k8s/05-db-sql-configmap.yaml` a partir dos SQLs reais. |

---

## 2. Pré-requisitos

### 2.1 Máquinas

Três máquinas Linux (VMs ou físicas), de preferência em hosts diferentes,
na **mesma sub-rede L2** e com IP fixo:

| Nó | Exemplo de IP | Papel |
|---|---|---|
| `k3s-node1` | `192.168.1.11` | k3s server (control plane + etcd + worker) |
| `k3s-node2` | `192.168.1.12` | k3s server (control plane + etcd + worker) |
| `k3s-node3` | `192.168.1.13` | k3s server (control plane + etcd + worker) |
| VIP | `192.168.1.240` | Único endereço externo da aplicação (MetalLB) |

Recursos mínimos recomendados por máquina:

- 2 vCPU (4 vCPU deixa o HPA confortável);
- 4 GB de RAM (8 GB é confortável);
- 20 GB de disco livre;
- Ubuntu Server 24.04/26.04 LTS, Debian 12/13 ou equivalente;
- hostnames únicos (`k3s-node1`, `k3s-node2`, `k3s-node3`);
- relógio sincronizado (systemd-timesyncd ou chrony).

> **Importante:** as três máquinas precisam estar na mesma rede L2
> (mesmo switch/VLAN, sem isolamento de portas entre clientes). O VIP
> precisa ser um IP livre, fora da faixa do DHCP, na mesma sub-rede dos
> nós. Em rede de campus, peça ao administrador/laboratório três IPs fixos
> e um IP livre para o VIP. Se a rede tiver isolamento de clientes
> (client isolation) ou roteamento entre sub-redes, o ARP do MetalLB não
> funciona.

Também é preciso uma **quarta máquina** (seu notebook, por exemplo) na
mesma rede L2 para testar o VIP de fora do cluster. Testar o VIP de dentro
de uma VPN, de outra sub-rede ou de um container Docker/WSL normalmente
não funciona por causa do ARP L2.

### 2.2 Portas

Se houver firewall ativo nos nós, libere:

| Porta | Protocolo | Entre | Uso |
|---|---|---|---|
| `6443` | TCP | nós e máquina de administração | API do Kubernetes/k3s |
| `2379-2380` | TCP | apenas entre os 3 nós | etcd |
| `10250` | TCP | entre os nós | kubelet |
| `8472` | UDP | entre os 3 nós | flannel VXLAN (rede dos pods) |
| `7946` | TCP e UDP | entre os 3 nós | memberlist do MetalLB speaker |
| `80` | TCP | rede do laboratório -> VIP | HTTP da aplicação |
| ICMP | — | rede do laboratório/nós | diagnósticos (`ping`) |

O tráfego entre pods (Galera 4567/4568/4444, MySQL 3306, backend 8080)
passa pela rede overlay do flannel; não é preciso expor essas portas no
host. O laboratório pode simplesmente desativar o firewall dos nós
(`sudo ufw disable` ou `sudo systemctl disable --now firewalld`) desde que
a rede seja isolada. Em caso de dúvida, libere todo o tráfego entre os IPs
dos três nós e as portas acima para a rede do laboratório.

### 2.3 Software na máquina de administração

- `kubectl` (o próprio k3s instala um; veja a seção 4.4);
- `bash`, `ssh`, `scp`, `curl`;
- Docker (em qualquer máquina com internet) para buildar as imagens;
- opcional: `k6` para o teste de carga (veja `loadtest/README.md`).

Os nós precisam de acesso à internet **ou** das imagens pré-carregadas:
o k3s baixa o binário na instalação, o MetalLB baixa suas imagens do
`quay.io` e o deploy usa `loja-backend:1.0`, `loja-frontend:1.0` e
`mariadb:11.8.10` (estas três vão no tar de `scripts/build-images.sh`).
Se a rede do campus bloquear a internet, veja a observação ao final da
seção 6.

---

## 3. Preparação das três máquinas (repetir em todas)

### 3.1 Hostname e IP fixo

Defina hostnames diferentes:

```bash
# no node1
sudo hostnamectl set-hostname k3s-node1
# no node2
sudo hostnamectl set-hostname k3s-node2
# no node3
sudo hostnamectl set-hostname k3s-node3
```

No Ubuntu Server, descubra a interface e o gateway atuais e troque o DHCP
por IP fixo via netplan (exemplo do node1; nos outros nós mude o IP):

```bash
ip -br link                  # ex.: enp0s3 (VirtualBox) ou ens18 (Proxmox)
ip route | grep default      # ex.: default via 192.168.1.1
```

```yaml
# /etc/netplan/01-static.yaml (exemplo para o node1)
network:
  version: 2
  ethernets:
    enp0s3:
      dhcp4: false
      dhcp6: false
      addresses:
        - 192.168.1.11/24
      routes:
        - to: default
          via: 192.168.1.1
      nameservers:
        addresses: [1.1.1.1, 8.8.8.8]
```

```bash
sudo chmod 600 /etc/netplan/01-static.yaml
sudo netplan try          # testa por 120 s; pressione Enter para manter
```

Se já existir outro arquivo em `/etc/netplan/`, mova-o para backup antes
(`sudo mv /etc/netplan/50-cloud-init.yaml /root/`) para não deixar duas
configurações conflitantes. Confira:

```bash
ip -br addr
ip route
```

Adicione os nós e o VIP ao `/etc/hosts` de **todas** as máquinas (ajuste
os IPs):

```text
192.168.1.11 k3s-node1
192.168.1.12 k3s-node2
192.168.1.13 k3s-node3
192.168.1.240 loja-vip
```

### 3.2 Swap, relógio e firewall

Desative o swap para evitar instabilidade do kubelet:

```bash
sudo swapoff -a
sudo sed -i -E '/^[^#].*[[:space:]]swap[[:space:]]/ s/^/#/' /etc/fstab
swapon --show   # deve ficar vazio
```

Garanta o relógio sincronizado:

```bash
timedatectl status
sudo timedatectl set-ntp true
```

Se houver firewall e você não for desativá-lo, libere as portas da seção
2.2. Exemplo com `ufw` (repita nos três nós; ajuste os IPs):

```bash
# Libere o SSH ANTES de ativar o ufw, senao o acesso remoto cai.
sudo ufw allow OpenSSH
sudo ufw allow from 192.168.1.0/24 to any port 6443 proto tcp
sudo ufw allow from 192.168.1.11 to any port 2379:2380 proto tcp
sudo ufw allow from 192.168.1.12 to any port 2379:2380 proto tcp
sudo ufw allow from 192.168.1.13 to any port 2379:2380 proto tcp
sudo ufw allow from 192.168.1.0/24 to any port 10250 proto tcp
sudo ufw allow from 192.168.1.0/24 to any port 8472 proto udp
sudo ufw allow from 192.168.1.0/24 to any port 7946
sudo ufw allow 80/tcp
sudo ufw --force enable
sudo ufw status verbose
```

### 3.3 Copiar o projeto/scripts para os nós

Leve o repositório (ou pelo menos a pasta `scripts/`) para as três
máquinas. Exemplo com `scp` a partir da máquina de administração, onde o
repositório está em `~/projeto_tp_so`:

```bash
scp -r ~/projeto_tp_so usuario@192.168.1.11:~/projeto_tp_so
scp -r ~/projeto_tp_so usuario@192.168.1.12:~/projeto_tp_so
scp -r ~/projeto_tp_so usuario@192.168.1.13:~/projeto_tp_so
```

Os scripts têm quebras de linha LF (o `.gitattributes` garante isso no
Git). Se você editou algum script no Windows, rode `dos2unix` ou
`sed -i 's/\r$//'` antes de executar.

---

## 4. Instalar o cluster k3s HA (3 servers)

O k3s é instalado como serviço systemd e inicia sozinho no boot. O
primeiro server usa `--cluster-init` para criar o etcd embutido; os outros
dois entram com `--server` e o token. Os três usam
`--disable=servicelb --disable=traefik` porque o balanceamento será feito
pelo MetalLB (e não há Ingress; o Nginx do frontend faz o proxy).

Os dois scripts fixam a versão `v1.37.4+k3s1` (padrão de `K3S_VERSION`)
e instalam as mesmas flags de detecção rápida de falha nos três server:

| Flag | Papel no orçamento de 60 s |
|---|---|
| `--kubelet-arg=node-status-update-frequency=5s` | heartbeat do nó a cada 5 s (padrão 10 s) |
| `--kube-controller-manager-arg=node-monitor-period=5s` | frequência com que o controller-manager avalia os nós |
| `--kube-controller-manager-arg=node-monitor-grace-period=20s` | marca o nó como `NotReady` após 20 s sem heartbeat (padrão 40 s) |
| `--kube-apiserver-arg=default-not-ready-toleration-seconds=30` | pods toleram 30 s em nó `NotReady` antes de poderem ser recriados (padrão 300 s) |
| `--kube-apiserver-arg=default-unreachable-toleration-seconds=30` | o mesmo para nó inalcançável |

Com isso, um nó desligado à força vira `NotReady` em ~20–30 s, seus pods
saem dos endpoints e os dois nós restantes continuam atendendo pelo VIP e
pelo banco (quórum 2/3 do Galera).

### 4.1 Primeiro nó (node1)

Descubra a interface da rede local. Exemplo:

```bash
ip -br addr
# eth0/ens18/enp0s3 é a interface que tem o IP 192.168.1.11
```

Instale como root, fixando o IP e (se necessário) a interface do flannel:

```bash
cd ~/projeto_tp_so
sudo NODE_IP=192.168.1.11 FLANNEL_IFACE=eth0 bash scripts/k3s-server-1.sh
```

- `NODE_IP` é obrigatório e deve ser o IP fixo da máquina.
- `FLANNEL_IFACE` é opcional; use quando a máquina tem mais de uma
  interface e o k3s escolheria a errada. O valor é o nome da interface
  (ex.: `eth0`, `ens18`, `enp0s3`).
- `K3S_VERSION` é opcional; o padrão do script é `v1.37.4+k3s1`. Se
  precisar trocar, consulte `https://github.com/k3s-io/k3s/releases` e
  passe o mesmo valor nos três nós (ex.: `K3S_VERSION=v1.37.5+k3s1`).

Ao final, o script mostra os nós e o **token**. Guarde o token; ele será
usado nos outros dois nós:

```bash
sudo cat /var/lib/rancher/k3s/server/node-token
```

> O primeiro server pode demorar alguns segundos até a API responder.
> O script já espera por isso.

### 4.2 Entrar com node2 e node3

Em **cada** um dos outros dois nós, rode (trocando IP, token e interface):

```bash
cd ~/projeto_tp_so
sudo NODE_IP=192.168.1.12 \
     SERVER_URL=https://192.168.1.11:6443 \
     K3S_TOKEN=K10...token... \
     FLANNEL_IFACE=eth0 \
     bash scripts/k3s-server-join.sh
```

No node3, use `NODE_IP=192.168.1.13` e o mesmo `SERVER_URL`/token.

Os três nós são **server** (control plane + etcd + worker). Não há um nó
"master" especial: se o node1 cair, o cluster continua com o etcd nos
outros dois. O `SERVER_URL` aponta para o node1 durante a instalação; depois
de instalado, o k3s conhece os demais membros do etcd.

### 4.3 Conferir o cluster

No node1 (ou em qualquer nó com `kubectl` configurado):

```bash
sudo k3s kubectl get nodes -o wide
sudo k3s kubectl get pods -n kube-system
sudo k3s kubectl get endpoints kubernetes
```

O primeiro comando deve mostrar **3 nós `Ready`**. O último deve mostrar
**3 endereços `:6443`** no endpoint do serviço `kubernetes`, comprovando os
três control planes. Se um nó não aparecer, veja os logs:

```bash
sudo journalctl -u k3s -n 100 --no-pager
```

### 4.4 Configurar o kubectl

O k3s instala o binário `kubectl` como um atalho para `k3s kubectl`. Crie o
symlink em cada nó (se ainda não existir) e copie o kubeconfig:

```bash
sudo ln -sf /usr/local/bin/k3s /usr/local/bin/kubectl
mkdir -p ~/.kube
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown "$(id -u):$(id -g)" ~/.kube/config
sed -i 's/127.0.0.1/192.168.1.11/' ~/.kube/config
```

O `sed` troca o endereço local do kubeconfig pelo IP do node1, para que a
máquina de administração também consiga usar. Se você rodar `kubectl` em
outro nó e o node1 estiver desligado, gere o kubeconfig a partir do próprio
nó (cada server tem `/etc/rancher/k3s/k3s.yaml`) ou copie o kubeconfig do
node2/node3 e troque o IP.

Teste:

```bash
kubectl get nodes
kubectl get --raw='/readyz?verbose'
```

---

## 5. MetalLB e o VIP

O k3s vem com o `servicelb`, mas ele foi desativado na instalação. O VIP
será entregue pelo **MetalLB em modo L2** (ARP), que funciona em rede local
sem precisar de roteador/BGP.

### 5.1 Instalar o MetalLB

No node1, com `kubectl` funcionando:

```bash
kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.16.2/config/manifests/metallb-native.yaml

kubectl -n metallb-system rollout status deployment/controller --timeout=5m
kubectl -n metallb-system rollout status daemonset/speaker --timeout=5m
kubectl -n metallb-system get pods -o wide
```

O speaker roda em todos os nós. O controller é quem distribui os IPs do
pool para os Services `LoadBalancer`.

### 5.2 Escolher o VIP

Edite `k8s/metallb/ipaddresspool.yaml` e troque o exemplo pelo IP livre da
sua rede:

```yaml
spec:
  addresses:
    - 192.168.1.240/32
```

Regras para o VIP:

- ser um IP **livre** (ninguém pode estar usando; teste com `ping` antes);
- estar **fora da faixa do DHCP**;
- estar na **mesma sub-rede L2** dos três nós;
- não ser o IP de um dos nós nem o gateway.

O pool tem **um único endereço** e `autoAssign: true`. Só o Service
`frontend` é `LoadBalancer`, então esse IP será usado exatamente uma vez.

### 5.3 Aplicar o pool e o anúncio L2

```bash
kubectl apply -f k8s/metallb/ipaddresspool.yaml
kubectl apply -f k8s/metallb/l2advertisement.yaml

kubectl -n metallb-system get ipaddresspool,l2advertisement
```

Ainda não haverá VIP atribuído (o Service do frontend só é criado no
deploy). Depois do deploy, confira com:

```bash
kubectl -n loja get svc frontend
kubectl -n loja describe svc frontend | grep -i -A2 "announcing"
```

---

## 6. Imagens da aplicação

As imagens `loja-backend:1.0` e `loja-frontend:1.0` são construídas a
partir dos Dockerfiles do repositório. O cluster k3s usa o containerd
interno, então a imagem precisa estar **em cada um dos três nós** (não
basta estar no Docker da máquina de build).

### 6.1 Buildar e empacotar (máquina com Docker)

Na máquina de administração, com o repositório e Docker funcionando:

```bash
cd ~/projeto_tp_so
bash scripts/build-images.sh
```

O script:

1. builda `loja-backend:1.0` com `--platform linux/amd64`;
2. builda `loja-frontend:1.0` com `--platform linux/amd64`;
3. baixa `mariadb:11.8.10`;
4. gera `loja-images.tar` com as três imagens.

Se todos os nós forem ARM64 (por exemplo, Raspberry Pi), rode
`PLATFORM=linux/arm64 bash scripts/build-images.sh`. O padrão amd64 é o
caso comum de VMs x86.

### 6.2 Levar o tar para os três nós

```bash
scp loja-images.tar usuario@192.168.1.11:/tmp/
scp loja-images.tar usuario@192.168.1.12:/tmp/
scp loja-images.tar usuario@192.168.1.13:/tmp/
```

### 6.3 Importar no containerd do k3s (root, nos três nós)

```bash
# no node1
ssh usuario@192.168.1.11 'sudo k3s ctr images import /tmp/loja-images.tar'
# no node2
ssh usuario@192.168.1.12 'sudo k3s ctr images import /tmp/loja-images.tar'
# no node3
ssh usuario@192.168.1.13 'sudo k3s ctr images import /tmp/loja-images.tar'
```

Se preferir, copie a pasta `scripts/` e rode em cada nó:

```bash
sudo bash scripts/import-images.sh /tmp/loja-images.tar
```

Confira em cada nó:

```bash
sudo k3s ctr images ls | grep -E 'loja-(backend|frontend)|mariadb'
```

Devem aparecer `docker.io/library/mariadb:11.8.10`,
`docker.io/library/loja-backend:1.0` e
`docker.io/library/loja-frontend:1.0` (os nomes exatos podem variar um
pouco, mas as tags `1.0` e `11.8.10` devem estar lá).

> **Sem internet no campus:** o tar já inclui o MariaDB, então os nós não
> precisam baixá-lo. O MetalLB ainda precisa das imagens
> `quay.io/metallb/controller:v0.16.2` e
> `quay.io/metallb/speaker:v0.16.2`; se o cluster não tiver internet,
> baixe-as em uma máquina com Docker, salve em um tar e importe com
> `k3s ctr images import` antes de aplicar o manifesto do MetalLB. O k3s
> em si precisa do binário de instalação; para uma instalação offline,
> use o modo air-gap documentado em `https://docs.k3s.io/installation/airgap`.

---

## 7. Deploy da aplicação

### 7.1 Trocar as senhas (antes do primeiro deploy)

Edite `k8s/01-secret.yaml` e troque:

- `MARIADB_ROOT_PASSWORD` (root do MariaDB/Galera);
- `DB_PASS` (usuário `loja`, usado pelo backend);
- `JWT_SECRET` (mínimo 32 bytes);
- `ADMIN_PASSWORD` (usuário admin da loja).

Regras importantes para a senha do root:

- use apenas letras, números, `-` e `_`;
- **não use `:`** (o Galera usa `usuario:senha` no `wsrep_sst_auth`);
- evite espaços, `#`, aspas e `$` (quebram o arquivo de credenciais das
  probes).

O `k8s/01-secret.yaml` é lido pelo MariaDB no primeiro boot. Se você mudar
a senha do root **depois** que o banco já foi inicializado, o valor dentro
do PVC continua o antigo e o Job `db-init`/backend vão falhar com acesso
negado. Nesse caso, ou altere a senha dentro do banco, ou recrie os PVCs
(perdendo os dados). Troque tudo antes do primeiro `deploy.sh`.

Se quiser gerar um JWT seguro:

```bash
openssl rand -base64 48
```

### 7.2 Rodar o deploy

No node1, com `kubectl` configurado e o VIP já editado:

```bash
cd ~/projeto_tp_so
bash scripts/deploy.sh
```

O script faz, nesta ordem:

1. confere `kubectl`, acesso ao cluster, MetalLB e se o VIP de exemplo
   ainda está no pool (aborta se estiver, para evitar um VIP inválido);
2. aplica namespace, pool/anúncio do MetalLB, Secret, ConfigMaps, Galera
   e Services;
3. espera o StatefulSet `db` ficar pronto (o primeiro SST pode levar
   alguns minutos);
4. aplica o Job `db-init` e espera a conclusão (schema + dados iniciais);
5. aplica backend, frontend e HPA;
6. espera os deployments e o VIP aparecer;
7. faz um `curl` no VIP e mostra o estado final dos pods.

Tempos esperados no primeiro deploy:

- Galera: ~1 a 5 minutos (db-0 inicializa, db-1 e db-2 recebem SST);
- Job `db-init`: segundos depois do Galera pronto;
- backend: ~30 a 90 segundos (startup do Spring + schema);
- frontend: segundos.

Se algo falhar, o script mostra os logs do Job e para com uma mensagem.
Não saia rodando `kubectl delete` no desespero: veja a seção 12.

### 7.3 Reaplicar depois de mudanças

O deploy é idempotente. Para aplicar uma mudança de manifesto:

```bash
bash scripts/deploy.sh
```

O Job `db-init` tem `ttlSecondsAfterFinished: 600`: depois de 10 minutos
ele é removido. No próximo deploy ele é recriado e roda de novo; como o SQL
usa `CREATE TABLE IF NOT EXISTS` e `INSERT IGNORE`, isso não duplica dados.

Se você alterar `database/scripts/init.sql` ou
`back/demo/src/main/resources/data.sql`, regenere o ConfigMap antes do
deploy:

```bash
node scripts/render-db-sql-configmap.js
```

---

## 8. Acessar e verificar

### 8.1 URL e usuário admin

Descubra o VIP atribuído:

```bash
kubectl -n loja get svc frontend
# NAME       TYPE           CLUSTER-IP     EXTERNAL-IP     PORT(S)
# frontend   LoadBalancer   10.43.x.y      192.168.1.240   80:3xxxx/TCP
```

Abra no navegador de uma máquina na mesma rede L2:

```text
http://192.168.1.240/
```

Usuário admin inicial (a menos que você tenha trocado no Secret):

```text
e-mail: admin@loja.com
senha:  Admin@troque-2026
```

Teste também a API pelo proxy do Nginx:

```bash
curl -s http://192.168.1.240/api/produtos?page=0&size=3 | head
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.1.240/
```

### 8.2 Script de validação

```bash
bash scripts/validate-ha.sh
```

Ele confere:

- 3 nós;
- 3 pods de frontend, backend e db, em 3 nós diferentes;
- Services, endpoints, HPA e MetalLB;
- HTTP 200 no VIP;
- `wsrep_cluster_size=3`, `wsrep_ready=ON` e
  `wsrep_local_state_comment=Synced`.

Saída esperada no final:

```text
RESULTADO: cluster saudavel e dentro do esperado.
```

Se algo estiver fora, o script imprime `FALHA` e sai com código 1.

### 8.3 Conferências manuais

Distribuição dos pods:

```bash
kubectl -n loja get pods -o wide
```

Cada linha de `frontend`, `backend` e `db` deve estar em um nó diferente
(`NODE` diferentes). O HPA pode mostrar mais de 3 backends sob carga; o
mínimo é 3.

Endpoints e Services:

```bash
kubectl -n loja get endpoints
kubectl -n loja get endpointslices
```

Galera:

```bash
kubectl -n loja exec db-0 -- mariadb \
  --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
  -e "SHOW STATUS LIKE 'wsrep_cluster_size'; \
      SHOW STATUS LIKE 'wsrep_ready'; \
      SHOW STATUS LIKE 'wsrep_local_state_comment';"
```

Saída esperada:

```text
wsrep_cluster_size	3
wsrep_ready	ON
wsrep_local_state_comment	Synced
```

HPA e métricas:

```bash
kubectl -n loja get hpa
kubectl top nodes
kubectl top pods -n loja
```

O HPA pode levar ~1 minuto para mostrar CPU (metrics-server). O alvo é 60%
do **request** de CPU do backend (`200m`), ou seja, 120m por pod.

MetalLB:

```bash
kubectl -n metallb-system get pods -o wide
kubectl -n loja describe svc frontend | grep -i -A3 "announcing"
```

---

## 9. Testes de resiliência

Faça os testes com o cluster saudável (`validate-ha.sh` passando). Use uma
máquina **fora do cluster** na mesma rede L2 para medir o VIP.

### 9.1 Medir o VIP de fora do cluster

Em um terminal da máquina externa (notebook na mesma rede):

```bash
bash scripts/monitor-vip.sh 192.168.1.240 300
```

Ele testa `http://192.168.1.240/` a cada segundo e imprime horário + código
HTTP. Ao final mostra a maior indisponibilidade consecutiva e compara com o
limite de 60 s (código de saída 2 se passar). Deixe esse terminal rodando
enquanto você executa os testes de falha.

### 9.2 Escrita e consistência no banco

Antes de derrubar qualquer coisa, rode:

```bash
bash scripts/test-db-write.sh
```

O script cria a tabela `lojadb.teste_resiliencia` (se não existir), grava
uma linha com um marcador único e lê o marcador em todos os pods do banco.
A saída esperada é `escrita OK` e `viu o marcador (count=1)` em cada pod
disponível.

Depois de cada teste de falha, rode de novo. Guarde os marcadores para
mostrar na apresentação que os dados continuam lá.

### 9.3 Queda de um pod (frontend ou backend)

Escolha um pod e apague-o:

```bash
kubectl -n loja get pods -l app=frontend -o wide
kubectl -n loja delete pod <nome-do-pod-frontend>
```

O Deployment recria o pod (o ReplicaSet mantém 3). Enquanto ele sobe, os
outros dois continuam atendendo. Acompanhe:

```bash
kubectl -n loja get pods -o wide -w
```

Teste o mesmo com o backend:

```bash
kubectl -n loja get pods -l app=backend -o wide
kubectl -n loja delete pod <nome-do-pod-backend>
```

O que observar:

- o Service continua com endpoints nos outros pods;
- o site/API não fica indisponível (pode haver um erro isolado durante a
  troca de endpoint, normal);
- o novo pod sobe em um nó e volta a ficar `Ready`.

Isso demonstra auto-recuperação e a importância das 3 réplicas.

### 9.4 Queda do banco (1 pod do Galera)

Apague um pod do banco que **não** seja o db-0 (para não testar bootstrap
logo de cara):

```bash
kubectl -n loja delete pod db-2
```

Acompanhe:

```bash
kubectl -n loja get pods -l app=db -o wide -w
kubectl -n loja logs db-1 --tail=50
```

O `db-2` é recriado pelo StatefulSet, reutiliza o PVC e volta ao cluster
(IST/SST). Enquanto isso, `db-0` e `db-1` mantêm o quórum (2 de 3).

Verifique o tamanho do cluster:

```bash
kubectl -n loja exec db-0 -- mariadb \
  --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
  -e "SHOW STATUS LIKE 'wsrep_cluster_size';"
```

Durante a ausência do db-2 deve mostrar `2`; depois que ele voltar, `3`.

Rode `bash scripts/test-db-write.sh` durante e depois da queda do pod.

### 9.5 Queda de uma máquina inteira (teste principal)

Use o **node2 ou node3** para desligar, mantendo o node1 com o `kubectl`.
Antes, veja onde estão os pods:

```bash
kubectl -n loja get pods -o wide
```

1. Na máquina externa, inicie o monitor por 5 minutos:

   ```bash
   bash scripts/monitor-vip.sh 192.168.1.240 300
   ```

2. Em outro terminal, desligue o node2:

   ```bash
   ssh usuario@192.168.1.12 'sudo poweroff'
   ```

3. Acompanhe o cluster pelo node1:

   ```bash
   kubectl get nodes -w
   ```

   Com `node-status-update-frequency=5s`, `node-monitor-period=5s` e
   `node-monitor-grace-period=20s`, o node2 passa para `NotReady` em
   ~20 a 30 segundos. O nó continua no cluster (o etcd tem quórum com os
   outros dois); os pods dele saem dos endpoints quando o nó é marcado
   como não pronto.

4. Verifique o banco (deve sobrar 2 de 3):

   ```bash
   kubectl -n loja get pods -l app=db -o wide
   kubectl -n loja exec <db-vivo> -- mariadb \
     --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
     -e "SHOW STATUS LIKE 'wsrep_cluster_size';"
   ```

5. Continue aceitando escritas e confira a réplica:

   ```bash
   bash scripts/test-db-write.sh
   ```

   O script tenta db-0, db-1 e db-2; o pod do nó desligado não responde e
   é pulado. O marcador novo tem que aparecer nos dois pods vivos e, depois
   que o nó voltar, no terceiro também.

6. Teste também a API pelo VIP de fora:

   ```bash
   curl -s -o /dev/null -w '%{http_code}\n' http://192.168.1.240/
   curl -s "http://192.168.1.240/api/produtos?page=0&size=1" | head
   ```

7. Aguarde o monitor terminar (ou Ctrl+C) e veja o resultado:

   ```text
   Maior indisponibilidade consecutiva: Xs (limite: 60s)
   RESULTADO: dentro do limite.
   ```

   O valor esperado fica abaixo de 60 s. A queda do nó é detectada em
   ~20-30 s e o MetalLB troca o líder do VIP em poucos segundos.

8. Ligue o node2 novamente:

   ```bash
   # na máquina física/console da VM, ou após o boot:
   kubectl get nodes -w
   ```

   Espere o nó voltar para `Ready` (~30-60 s). O pod do banco que estava
   nele reinicia, reutiliza o PVC e volta ao Galera (IST). Confira:

   ```bash
   kubectl -n loja get pods -o wide
   kubectl -n loja exec db-0 -- mariadb \
     --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
     -e "SHOW STATUS LIKE 'wsrep_cluster_size'; SHOW STATUS LIKE 'wsrep_local_state_comment';"
   bash scripts/test-db-write.sh
   ```

   O `wsrep_cluster_size` volta a `3` e o script de escrita mostra o
   marcador antigo e o novo nos três pods: os dados foram preservados.

> Se o nó ficou desligado por mais de ~5 minutos, o Kubernetes pode ter
> removido os pods dele (eviction). Os Deployments de frontend/backend
> criam substitutos nos nós vivos; quando o nó volta, pode ficar uma
> distribuição 2+1. Para voltar a ter uma réplica por nó:
>
> ```bash
> kubectl -n loja rollout restart deployment/frontend deployment/backend
> ```
>
> O StatefulSet do banco não perde o PVC: o pod do nó que voltou é
> recriado no mesmo nó (o volume `local-path` é preso ao nó).

### 9.6 Queda do nó que está anunciando o VIP

O VIP fica em um nó por vez (líder L2 do MetalLB). Para forçar a troca,
descubra o líder e desligue justamente esse nó:

```bash
kubectl -n loja describe svc frontend | sed -n '/Events/,$p'
kubectl -n metallb-system logs ds/speaker --tail=100 | grep -i "announcing\|leader"
```

As mensagens e eventos mostram de qual nó o VIP está sendo anunciado (por
exemplo, `announcing from node "k3s-node2"`). Inicie o `monitor-vip.sh` na máquina
externa e desligue esse nó. O MetalLB detecta a saída do líder via
memberlist e outro speaker passa a responder ARP pelo VIP. O tempo de
troca é de poucos segundos e entra no total medido pelo monitor. Depois
ligue o nó de volta.

Se o nó desligado em 9.5 já era o líder, esse teste já foi coberto; para
observar a troca explicitamente, escolha o nó líder no momento.

### 9.7 Autoescalonamento (HPA)

O HPA do backend está em `k8s/09-hpa.yaml`: mínimo 3, máximo 6, alvo de
60% de CPU média por pod (request de `200m`).

```bash
kubectl -n loja get hpa -w
```

Em outro terminal, na máquina externa:

```bash
BASE_URL=http://192.168.1.240 k6 run loadtest/teste.js
```

Durante o teste, o HPA deve aumentar o backend até 6 réplicas; depois que
a carga termina, ele reduz de volta para 3 (scale-down com janela de
estabilização de 120 s e no máximo 1 pod por minuto). Veja detalhes e o
roteiro completo em `loadtest/README.md`.

> O HPA só existe para o backend. Frontend e banco permanecem com 3
> réplicas fixas. O mínimo 3 do backend garante a regra "uma réplica por
> nó" mesmo sem carga.

### 9.8 Tabela de resultados (preencher na apresentação)

| Teste | O que observar | Esperado | Resultado medido |
|---|---|---|---|
| `validate-ha.sh` | 3 pods por componente em 3 nós, Galera 3/Synced, VIP 200 | Tudo OK | |
| `test-db-write.sh` antes | Marcador em db-0, db-1, db-2 | 3 pods com count=1 | |
| Apagar pod frontend/backend | Pods recriados, site no ar | Sem queda prolongada | |
| Apagar pod db-2 | `wsrep_cluster_size` 3 -> 2 -> 3 | Escrita continua | |
| Desligar node2/node3 | Nó NotReady, Galera 2/3, escrita continua, VIP responde | Queda <= 60 s | |
| Religar o nó | Nó Ready, Galera 3/3, dados antigos e novos presentes | Dados preservados | |
| Desligar líder do MetalLB | VIP migra para outro nó | Queda <= 60 s | |
| Carga k6 + HPA | Backend 3 -> 6 -> 3 | Escala e volta | |

---

## 10. Desligamento e reinício

### 10.1 Desligar tudo com segurança

A ordem importa para o Galera gravar o estado de saída limpo
(`safe_to_bootstrap: 1` no último nó a sair, que será o `db-0`).

1. Desligue o banco de forma limpa (os pods saem em ordem: db-2, db-1,
   db-0; o db-0 sai por último):

   ```bash
   kubectl -n loja scale statefulset db --replicas=0
   kubectl -n loja wait --for=delete pod/db-0 pod/db-1 pod/db-2 --timeout=180s
   ```

2. Desligue frontend e backend (opcional, mas evita pods em erro durante
   o desligamento):

   ```bash
   kubectl -n loja scale deployment frontend --replicas=0
   kubectl -n loja scale deployment backend --replicas=0
   ```

3. Desligue as máquinas (pode ser por SSH):

   ```bash
   ssh usuario@192.168.1.13 'sudo poweroff'
   ssh usuario@192.168.1.12 'sudo poweroff'
   ssh usuario@192.168.1.11 'sudo poweroff'
   ```

Os PVCs e os dados ficam nos discos das máquinas. **Não** rode
`kubectl delete namespace loja` nem apague `/var/lib/rancher/k3s/storage`
em um desligamento normal.

### 10.2 Religar tudo

1. Ligue as máquinas. Comece pelo node1, depois node2 e node3.
2. Espere o k3s subir e o nó aparecer:

   ```bash
   kubectl get nodes -w
   ```

   Com um nó só, o etcd ainda não tem quórum; a API pode ficar indisponível
   até o segundo nó subir. Espere os três `Ready`.

3. Rode o deploy, que restaura as réplicas (os manifestos têm `replicas:
   3`) e reaplica tudo de forma idempotente:

   ```bash
   cd ~/projeto_tp_so
   bash scripts/deploy.sh
   ```

   O StatefulSet sobe primeiro o `db-0`. Como o desligamento foi limpo, o
   `grastate.dat` do db-0 tem `safe_to_bootstrap: 1` e ele recria o cluster
   sozinho; depois db-1 e db-2 entram por SST. O Job `db-init` roda de novo
   sem duplicar dados e backend/frontend sobem.

4. Valide:

   ```bash
   bash scripts/validate-ha.sh
   bash scripts/test-db-write.sh
   ```

### 10.3 Reiniciar só a aplicação ou só o banco

Só a aplicação (não mexe no banco):

```bash
kubectl -n loja rollout restart deployment/backend deployment/frontend
kubectl -n loja rollout status deployment/backend --timeout=5m
kubectl -n loja rollout status deployment/frontend --timeout=5m
```

Só o banco (mantendo os dados):

```bash
kubectl -n loja scale statefulset db --replicas=0
kubectl -n loja wait --for=delete pod/db-0 pod/db-1 pod/db-2 --timeout=180s
kubectl -n loja scale statefulset db --replicas=3
kubectl -n loja rollout status statefulset/db --timeout=15m
```

> Durante o restart do banco o backend fica sem responder (readiness
> falha), mas o frontend continua servindo a página estática. É esperado.

---

## 11. Recuperação do Galera

### 11.1 Um nó/pod caiu

Nada manual é necessário. A maioria (2 de 3) mantém o quórum. Quando o
nó volta, o kubelet/StatefulSet inicia o pod com o PVC existente, o
`start-galera.sh` vê os peers prontos e entra no cluster. O Galera usa
IST (Incremental State Transfer) se possível; se o nó ficou muito tempo
fora, usa SST via `mariabackup`.

Logs úteis:

```bash
kubectl -n loja logs db-0 --tail=100
kubectl -n loja logs db-1 --tail=100
kubectl -n loja logs db-2 --tail=100
```

### 11.2 Dois nós caíram (perda de quórum)

Com apenas 1 de 3, o Galera não aceita escritas e o `db` não passa a
maioria. Ligue um dos nós que caiu (ou o pod) e espere o cluster voltar a
2/3. Não tente forçar bootstrap com outro nó ainda vivo: isso pode criar
um segundo cluster (split-brain).

### 11.3 Queda bruta dos três nós (sem desligamento limpo)

Se as três máquinas perderem energia simultaneamente, pode ser que nenhum
`grastate.dat` tenha `safe_to_bootstrap: 1`. O `db-0` vai entrar em
`CrashLoopBackOff` com a mensagem:

```text
ERRO: nenhum peer pronto e este no nao pode iniciar o cluster com seguranca.
```

Procedimento de recuperação assistida (faça com calma, com o cluster
desligado):

1. Garanta que o StatefulSet está em zero pods:

   ```bash
   kubectl -n loja scale statefulset db --replicas=0
   kubectl -n loja wait --for=delete pod/db-0 pod/db-1 pod/db-2 --timeout=180s
   ```

2. Inspecione o `grastate.dat` de cada PVC (db-0, db-1, db-2). Exemplo
   para o db-0:

   ```bash
   kubectl -n loja run inspect-db0 --rm -it --restart=Never \
     --image=mariadb:11.8.10 \
     --overrides='{"spec":{"containers":[{"name":"inspect","image":"mariadb:11.8.10","command":["bash"],"stdin":true,"tty":true,"volumeMounts":[{"name":"data","mountPath":"/var/lib/mysql"}]}],"volumes":[{"name":"data","persistentVolumeClaim":{"claimName":"data-db-0"}}]}}'
   ```

   Dentro do pod:

   ```bash
   cat /var/lib/mysql/grastate.dat
   ```

   Repita para `data-db-1` e `data-db-2`. Se o db-0 tiver
   `safe_to_bootstrap: 1`, basta escalar o banco para 3 e esperar:

   ```bash
   kubectl -n loja scale statefulset db --replicas=3
   kubectl -n loja rollout status statefulset/db --timeout=15m
   ```

3. Se **nenhum** tiver `safe_to_bootstrap: 1`, o caminho mais simples no
   laboratório é forçar o bootstrap pelo db-0, **somente com os outros dois
   comprovadamente desligados**:

   ```bash
   kubectl -n loja set env statefulset/db --containers=mariadb \
     ALLOW_UNSAFE_BOOTSTRAP=true
   kubectl -n loja scale statefulset db --replicas=1
   kubectl -n loja rollout status statefulset/db --timeout=10m
   ```

   Quando o db-0 estiver `Ready` (ele agora é um cluster de 1 nó), escale
   de volta para 3 (db-1 e db-2 entram por SST):

   ```bash
   kubectl -n loja scale statefulset db --replicas=3
   kubectl -n loja rollout status statefulset/db --timeout=15m
   ```

   Depois volte a proteção para `false` (isso faz um rolling restart do
   banco, um pod por vez):

   ```bash
   kubectl -n loja set env statefulset/db --containers=mariadb \
     ALLOW_UNSAFE_BOOTSTRAP=false
   kubectl -n loja rollout status statefulset/db --timeout=15m
   ```

   Alternativamente, rode `kubectl apply -f k8s/04-database.yaml` (o
   manifesto tem `ALLOW_UNSAFE_BOOTSTRAP: "false"`).

> **Atenção:** o bootstrap forçado só deve ser feito quando os outros nós
> do banco estão realmente fora. Se dois clusters forem criados, há perda
> de dados e é preciso reconstruir o cluster. Transações que estavam em
> andamento no momento da queda podem ser perdidas; o Galera replica de
> forma síncrona o que foi confirmado, então os dados já gravados
> normalmente estão em todos os nós.

### 11.4 PVC e o `local-path`

O k3s usa o StorageClass `local-path`, que cria volumes em
`/var/lib/rancher/k3s/storage` no nó onde o pod rodou. Por isso:

- o PVC do db-0 fica preso ao nó onde o db-0 rodou;
- se esse nó cair, o pod do banco não é reagendado para outro nó (fica
  `Pending`), mas os outros dois continuam com quórum;
- quando o nó volta, o pod volta a rodar nele com os mesmos dados;
- apagar o PVC (`kubectl delete pvc data-db-0`) apaga os dados do nó
  correspondente. Em um cluster de 3, um nó sem PVC pode receber SST dos
  outros dois, mas só faça isso com o cluster saudável.

---

## 12. Solução de problemas

### O Service `frontend` fica com `EXTERNAL-IP: <pending>`

1. Confirme que o MetalLB está instalado e com pods prontos:

   ```bash
   kubectl -n metallb-system get pods
   kubectl -n metallb-system logs deployment/controller --tail=100
   ```

2. Confirme o pool e o anúncio:

   ```bash
   kubectl -n metallb-system get ipaddresspool,l2advertisement
   kubectl -n loja describe svc frontend
   ```

3. Veja se o IP do pool está livre e na sub-rede certa. Um IP já usado por
   outro equipamento causa conflito de ARP (o VIP "oscila" ou não responde).

4. O Service precisa da anotação
   `metallb.universe.tf/address-pool: loja-vip` e o pool precisa existir
   antes do Service. O `deploy.sh` aplica o pool primeiro; se você aplicou
   os arquivos fora de ordem, rode o script de novo.

### O VIP responde nos nós mas não na máquina externa

- A máquina externa está na mesma sub-rede L2? VPN, Wi-Fi de visitantes,
  Docker/WSL e outra VLAN normalmente não funcionam.
- A rede tem isolamento de clientes (client isolation) ou bloqueia ARP?
  Peça ao administrador para permitir a comunicação na mesma VLAN.
- O firewall da máquina externa ou dos nós está bloqueando ICMP/HTTP?
- Teste `ping 192.168.1.240` e `arp -n 192.168.1.240` na máquina externa.
- Confira se outro equipamento já usa o VIP.

### `ImagePullBackOff` / `ErrImagePull`

As imagens precisam estar no nó onde o pod foi agendado. Importe o tar nos
**três** nós e confira:

```bash
sudo k3s ctr images ls | grep -E 'loja-(backend|frontend)|mariadb'
kubectl -n loja describe pod <pod> | tail -30
```

Se o pod está em um nó sem a imagem, importe no nó ou apague o pod para
tentar outro. O `imagePullPolicy` é `IfNotPresent`; se a tag existir mas o
conteúdo estiver velho, remova a imagem antiga e importe de novo.

### Pods do banco em `Pending`

- O `podAntiAffinity` obriga um pod por nó. Com menos de 3 nós `Ready`, o
  terceiro pod fica `Pending` (comportamento esperado).
- O PVC `local-path` é preso ao nó. Se o nó caiu, o pod dele fica
  `Pending` até o nó voltar; os outros dois mantêm o quórum.
- Veja o motivo:

  ```bash
  kubectl -n loja describe pod db-2
  kubectl -n loja get pvc
  ```

### Pod do banco em `CrashLoopBackOff` / SST falhando

```bash
kubectl -n loja logs db-1 --tail=200
kubectl -n loja describe pod db-1
```

Causas comuns:

- senha do root com `:` ou caractere especial (veja a seção 7.1);
- `wsrep_sst_auth` inválido porque o Secret foi trocado depois do primeiro
  boot;
- o doador não está pronto ou a rede overlay (8472/UDP) está bloqueada;
- o PVC tem dados de um cluster antigo e o `grastate.dat` está
  inconsistente (seção 11).

Se o `db-0` está saudável e os outros dois falham, o problema costuma ser
SST/credenciais. Se o `db-0` também falha, veja o `grastate.dat` e a seção
11.3.

### Job `db-init` falhou

```bash
kubectl -n loja logs job/db-init --tail=200
kubectl -n loja describe job db-init
```

- `Access denied`: senha do root diferente da que está no PVC (Secret
  trocado depois do primeiro boot). Veja a seção 7.1.
- `cluster_size < 2`: o Galera ainda não tem quórum; espere os pods
  ficarem `Ready` e rode `deploy.sh` de novo.
- `Table already exists` ou erro de schema: o Job é idempotente; se você
  alterou o SQL, regenere o ConfigMap com
  `node scripts/render-db-sql-configmap.js` e reaplique.
- Se o Job já falhou e você corrigiu a causa, apague-o para o `apply`
  recriar:

  ```bash
  kubectl -n loja delete job db-init
  kubectl apply -f k8s/06-db-init-job.yaml
  ```

### Backend em `CrashLoopBackOff`

```bash
kubectl -n loja logs deployment/backend --tail=200
kubectl -n loja describe pod -l app=backend | tail -40
```

- `Schema-validation: missing table`: o Job `db-init` não rodou ou falhou.
- `Unknown system variable 'transaction_isolation'`: a URL está usando
  `jdbc:mysql` com o MySQL Connector/J contra o MariaDB. No Kubernetes a
  URL correta é `jdbc:mariadb` (ConfigMap `loja-config`).
- `Connection refused`: o Service `db` está sem endpoints; veja o Galera.
- `JWT secret must be at least 32 bytes`: ajuste `JWT_SECRET`.

A liveness do backend não depende do banco de propósito: uma falha do
Galera não reinicia os três backends em cascata. A readiness depende do
banco, então o pod sai dos endpoints enquanto não consegue conectar.

### `HTTP 502` / `504` no site

O Nginx do frontend recebeu erro do backend. Confira:

```bash
kubectl -n loja get endpoints backend
kubectl -n loja get pods -l app=backend
kubectl -n loja logs deployment/backend --tail=100
```

Se o banco está em failover, aguarde a readiness do backend voltar. Se
todos os backends estão `Ready` mas o erro persiste, veja
`kubectl -n loja exec <pod-frontend> -- curl -s http://backend:8080/actuator/health`.

### HPA com `TARGETS: <unknown>`

O metrics-server ainda não coletou métricas ou não está pronto:

```bash
kubectl -n kube-system get pods -l k8s-app=metrics-server
kubectl top nodes
kubectl top pods -n loja
```

O k3s já inclui o metrics-server; espere ~1 minuto após o deploy. Se o
`kubectl top` falhar, veja os logs do metrics-server.

### Nó `NotReady` / API indisponível

- Um nó `NotReady` com os outros dois `Ready` é tolerável: o etcd mantém
  quórum e os pods dos outros nós atendem.
- Se **dois** nós caírem, o etcd perde quórum e a API fica indisponível.
  Ligue pelo menos um dos nós que caiu.
- Verifique o serviço no nó:

  ```bash
  sudo systemctl status k3s
  sudo journalctl -u k3s -n 100 --no-pager
  ```

- Relógio dessincronizado, IP duplicado na rede ou interface errada do
  flannel também derrubam o nó. Confira `ip -br addr`, `ip route` e o
  `FLANNEL_IFACE` usado na instalação.

### `deploy.sh` aborta dizendo que o VIP de exemplo ainda está no pool

Edite `k8s/metallb/ipaddresspool.yaml` e troque `192.168.1.240/32` pelo IP
livre da sua rede. Se for só um teste local e você realmente quiser usar o
exemplo, rode:

```bash
ALLOW_PLACEHOLDER_VIP=1 bash scripts/deploy.sh
```

### Mudei a senha do Secret depois do primeiro deploy

O MariaDB guarda a senha do root dentro do PVC. Trocar apenas o Secret não
altera a senha no banco. Para o laboratório, o mais simples é recriar os
PVCs (perde os dados) ou entrar no banco com a senha antiga e executar
`ALTER USER 'root'@'%' IDENTIFIED BY 'nova-senha';` (e o equivalente para
`root@localhost`). Planeje as senhas antes do primeiro deploy.

---

## 13. Mapa requisito -> implementação -> evidência

| Requisito do trabalho | Onde está implementado | Como provar |
|---|---|---|
| 3 máquinas, cada uma com k3s server | `scripts/k3s-server-1.sh` (primeiro, `--cluster-init`) e `scripts/k3s-server-join.sh` (dois joins como server) | `kubectl get nodes` mostra 3 `Ready`; `kubectl get endpoints kubernetes` mostra 3 IPs `:6443` |
| Frontend, backend e banco com 3 réplicas | `k8s/08-frontend.yaml`, `k8s/07-backend.yaml` e `k8s/04-database.yaml` com `replicas: 3` | `kubectl -n loja get pods` mostra 3 de cada; `validate-ha.sh` confere |
| Uma réplica por nó garantida por configuração | Banco: `podAntiAffinity` obrigatória. Frontend/backend: `topologySpreadConstraints` `maxSkew: 1`, `DoNotSchedule` | `kubectl -n loja get pods -o wide` mostra cada componente em um nó diferente; `validate-ha.sh` |
| Um único VIP disponível com qualquer máquina desligada | `k8s/08-frontend.yaml` (`LoadBalancer`) + `k8s/metallb/ipaddresspool.yaml` (um `/32`) + `l2advertisement.yaml` | `kubectl -n loja get svc frontend` mostra um único `EXTERNAL-IP`; `monitor-vip.sh` durante a queda de um nó |
| Banco com 3 réplicas, dados consistentes | MariaDB Galera em `k8s/04-database.yaml` e `k8s/03-galera-config.yaml`; Service `db` só com pods prontos | `wsrep_cluster_size=3`, `wsrep_ready=ON`, `wsrep_local_state_comment=Synced`; `test-db-write.sh` |
| Preservar os dados após falha | PVC `local-path` por pod, `persistentVolumeClaimRetentionPolicy: Retain`; Galera replica e recupera via IST/SST | Grave um marcador, desligue/religue um nó e leia o marcador nos 3 pods |
| Continuar aceitando escritas com uma máquina desligada | Quórum 2/3 do Galera; Service `db` com os pods restantes; backend com 2 réplicas vivas | `test-db-write.sh` durante a queda; `wsrep_cluster_size=2` |
| Instabilidade máxima de 60 s | 3 réplicas + PDB `minAvailable: 2`; probes separadas; MetalLB L2; k3s com heartbeat 5 s, `node-monitor-grace-period=20s` e tolerations 30 s; timeouts do Hikari | `monitor-vip.sh` mede a maior indisponibilidade e compara com 60 s |
| Entregar YAML/Helm e explicar | `k8s/*.yaml` e `k8s/metallb/*.yaml`; este guia | Apresentação e checklist abaixo |

> O projeto usa YAML puro (não Helm) para deixar explícitos todos os
> recursos e facilitar a explicação. O HPA não substitui as 3 réplicas:
> ele só aumenta o backend sob carga, com mínimo 3.

---

## 14. Checklist da apresentação

Antes de sair de casa/laboratório:

- [ ] Os três IPs fixos estão corretos e os três nós pingam entre si.
- [ ] O VIP está livre (teste `ping` antes) e fora do DHCP.
- [ ] O notebook de teste está na mesma rede L2 (sem VPN).
- [ ] `kubectl get nodes` mostra 3 nós `Ready`.
- [ ] `kubectl -n loja get pods -o wide` mostra 3 frontends, 3 backends e
      3 pods `db`, um por nó.
- [ ] `bash scripts/validate-ha.sh` termina com
      `RESULTADO: cluster saudavel e dentro do esperado.`
- [ ] `bash scripts/test-db-write.sh` mostra o marcador nos 3 pods.
- [ ] O site abre em `http://<VIP>/` e o login admin funciona.
- [ ] `bash scripts/monitor-vip.sh <VIP> 300` está pronto para rodar no
      notebook externo.
- [ ] Você sabe desligar/religar o nó de teste (IP, usuário, comando).
- [ ] Você tem o token/komandos de emergência à mão (seção 12).

Roteiro sugerido (10-15 min):

1. Mostre a arquitetura e o mapa de requisitos (seções 1 e 13).
2. Mostre `kubectl get nodes`, `get pods -o wide` e
   `validate-ha.sh` (3 réplicas, 1 por nó, VIP).
3. Mostre o Galera com `wsrep_cluster_size=3` e `Synced`; rode
   `test-db-write.sh`.
4. No notebook externo, inicie `monitor-vip.sh`.
5. Desligue o node2 (ou node3). Mostre o nó `NotReady`, o Galera 2/3 e
   rode `test-db-write.sh` de novo; mostre a API respondendo pelo VIP.
6. Espere o monitor terminar e mostre a maior indisponibilidade (< 60 s).
7. Religue o nó; mostre o Galera voltando a 3/3 e o marcador antigo
   presente nos 3 pods.
8. Se sobrar tempo, mostre o HPA com k6 (`loadtest/README.md`).
9. Encerre com o desligamento limpo (seção 10) ou deixe o cluster no ar
   para a arguição.

### Comandos de emergência (resumo)

```bash
# estado geral
kubectl get nodes -o wide
kubectl -n loja get pods -o wide
bash scripts/validate-ha.sh

# Galera
kubectl -n loja exec db-0 -- mariadb \
  --defaults-extra-file=/run/mysqld/.loja-probe.cnf -N -B \
  -e "SHOW STATUS LIKE 'wsrep_cluster_size'; SHOW STATUS LIKE 'wsrep_ready';"

# escrita/consistencia
bash scripts/test-db-write.sh

# medir o VIP de fora
bash scripts/monitor-vip.sh 192.168.1.240 300

# reiniciar só a aplicação
kubectl -n loja rollout restart deployment/backend deployment/frontend

# desligar o banco com segurança
kubectl -n loja scale statefulset db --replicas=0

# religar tudo (depois dos nós Ready)
bash scripts/deploy.sh
```

Para remover **tudo** e recomeçar do zero (apaga os dados):

```bash
kubectl delete namespace loja
# o namespace pode ficar em Terminating enquanto os PVCs são removidos
```

Use isso apenas se realmente quiser perder os dados. Para um simples
desligamento, use a seção 10.
