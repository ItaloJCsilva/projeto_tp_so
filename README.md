# TechHard no Kubernetes

A TechHard é uma loja online de eletrônicos executada em um cluster K3s de três nós. O frontend usa Angular e Nginx, a API usa Spring Boot e o banco MySQL InnoDB Cluster tem três instâncias. O kube-vip anuncia um IP virtual para acessar a loja.

```text
Navegador → IP virtual → Angular/Nginx → Spring Boot → MySQL Router → MySQL
```

## Requisitos

- Três máquinas Debian 13 ou Ubuntu Server na mesma rede, com endereços IP estáveis e comunicação entre elas.
- K3s na versão `v1.37.4+k3s1`, instalado como servidor nos três nós.
- Dois vCPU e pelo menos 3 GiB de RAM por máquina.
- Rede Bridge com suporte a ARP.
- Docker para construir as imagens, além de Git, SSH, `kubectl`, `curl`, `tar` e OpenSSL.
- Um endereço IPv4 livre na mesma rede para o IP virtual.

Antes da instalação, ajuste o nome da interface `vip_interface` em `k8s/vip.yaml` e o endereço `kube-vip.io/loadbalancerIPs` em `k8s/frontend.yaml`. O endereço de exemplo `192.168.0.240` precisa estar livre na sua rede.

## 1. Clonar e construir as imagens

No computador com Docker:

```bash
git clone <URL_DO_REPOSITORIO>
cd projeto_tp_so
docker build -t loja-backend:apresentacao back/demo
docker build -t loja-frontend:apresentacao frontend
docker save -o loja-imagens.tar loja-backend:apresentacao loja-frontend:apresentacao
tar -czf loja-manifestos.tar.gz k8s database/scripts/init.sql back/demo/src/main/resources/data.sql
```

Copie os arquivos para os nós. Troque usuário e IP pelos valores do seu ambiente:

```bash
scp loja-imagens.tar loja-manifestos.tar.gz usuario@IP_NODE1:~/
scp loja-imagens.tar usuario@IP_NODE2:~/
scp loja-imagens.tar usuario@IP_NODE3:~/
```

## 2. Instalar o K3s

Nos três nós, crie `/etc/rancher/k3s/config.yaml` antes de iniciar o serviço. Isso reserva os serviços LoadBalancer para o kube-vip:

```yaml
disable:
  - traefik
  - servicelb
```

No primeiro nó, instale a versão indicada e inicialize o cluster:

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='v1.37.4+k3s1' sh -s - server --cluster-init
sudo cat /var/lib/rancher/k3s/server/node-token
```

Una o segundo e o terceiro nó como servidores K3s. Em cada um, use o token do primeiro nó e substitua o IP:

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='v1.37.4+k3s1' K3S_TOKEN='TOKEN_DO_NODE1' sh -s - server --server https://IP_NODE1:6443
```

Em cada nó, importe as imagens e confirme que os três estão `Ready`:

```bash
sudo k3s ctr images import ~/loja-imagens.tar
sudo kubectl get nodes -o wide
```

## 3. Preparar kube-vip e o banco

No primeiro nó, extraia o pacote:

```bash
mkdir -p ~/loja
tar -xzf ~/loja-manifestos.tar.gz -C ~/loja
cd ~/loja
sudo kubectl create namespace loja
sudo kubectl apply -f k8s/vip.yaml
```

Distribua o CoreDNS entre os nós e instale as CRDs e o MySQL Operator conforme o guia em `docs/historico/ETAPA4_BANCO.md`. Aguarde o Operator ficar pronto antes de criar o banco.

Crie credenciais aleatórias. Faça isso uma única vez e mantenha esses Secrets para preservar o acesso ao banco:

```bash
sudo kubectl -n loja create secret generic mysql-root \
  --from-literal=rootUser=root --from-literal=rootHost=% \
  --from-literal=rootPassword="$(openssl rand -hex 20)"
sudo kubectl -n loja create secret generic credenciais-loja \
  --from-literal=DB_USER=loja \
  --from-literal=DB_PASS="$(openssl rand -hex 20)" \
  --from-literal=JWT_SECRET="$(openssl rand -hex 32)" \
  --from-literal=ADMIN_PASSWORD="$(openssl rand -hex 16)"
sudo kubectl -n loja create configmap sql-loja \
  --from-file=database/scripts/init.sql \
  --from-file=back/demo/src/main/resources/data.sql
sudo kubectl apply -f k8s/banco.yaml
sudo kubectl -n loja wait --for=jsonpath='{.status.cluster.onlineInstances}'=3 innodbcluster/lojadb --timeout=20m
sudo kubectl -n loja wait --for=condition=complete job/preparar-banco --timeout=20m
```

## 4. Publicar e acessar a loja

No primeiro nó, aplique o backend e depois o frontend:

```bash
sudo kubectl apply -f k8s/backend.yaml
sudo kubectl -n loja rollout status deploy/backend --timeout=10m
sudo kubectl apply -f k8s/frontend.yaml
sudo kubectl -n loja rollout status deploy/frontend --timeout=10m
sudo kubectl -n loja get svc frontend
```

Abra no navegador o IP virtual configurado em `k8s/frontend.yaml`. Para verificar a instalação:

```bash
sudo kubectl get nodes
sudo kubectl -n loja get pods -o wide -L mysql.oracle.com/cluster-role
sudo kubectl -n loja get innodbcluster,pvc,svc,lease
```

Com o cluster pronto, os três nós devem estar `Ready`, frontend e backend devem ter três réplicas distribuídas, e o MySQL deve mostrar três instâncias `ONLINE`.

## Manifestos principais

- `k8s/vip.yaml`: kube-vip e eleição do endereço da loja.
- `k8s/frontend.yaml`: Angular, Nginx e IP virtual.
- `k8s/backend.yaml`: API Spring Boot.
- `k8s/banco.yaml`: MySQL InnoDB Cluster e carga inicial do catálogo.

Três VMs no mesmo computador permitem ensaiar a falha de uma VM, mas não simulam a falha do computador que hospeda todas elas. Nunca publique arquivos `.env`, senhas, tokens ou chaves privadas no GitHub.
