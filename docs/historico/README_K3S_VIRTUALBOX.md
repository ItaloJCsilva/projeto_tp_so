> **Arquivo histórico.** Esta versão usava scripts e manifestos removidos. Para instalar e apresentar a loja hoje, siga o [README atual](../../README.md).

# Kubernetes com K3s em três VMs Ubuntu no VirtualBox

Consulte o guia dos scripts (scripts/README.md) para entender o que cada comando faz antes de executá-lo.

Este guia acompanha a instalação da loja em um PC Windows com 16 GB de RAM. Ao final, você poderá abrir a loja no navegador, desligar uma VM e verificar se os pedidos continuam disponíveis e se o sistema aceita novas gravações.

> **Ensaio local e apresentação no campus**  
> Três VMs no mesmo PC permitem ensaiar a queda de uma VM. Se o PC desligar, as três param juntas. Para a avaliação, o enunciado (Projeto-Kubernetes-texto.pdf) exige três máquinas físicas diferentes. Se usar VMs, coloque uma em cada computador e use rede em modo Bridge.

| O que você quer fazer? | Por onde começar |
|---|---|
| Montar o ambiente pela primeira vez | [Preparação](#preparacao) |
| Instalar o K3s nas VMs já preparadas | [Cluster](#cluster) |
| Colocar a loja no ar | [Banco e aplicação](#loja) |
| Ensaiar o teste do professor | [Teste de falha](#teste) |
| Ligar ou desligar o ambiente já instalado | [Uso diário](#uso-diario) |
| Investigar um erro | [Diagnóstico](#diagnostico) |

## O que roda em cada lugar

O **VirtualBox** cria três computadores virtuais. Cada um é um **nó**. O **K3s** é a distribuição do Kubernetes que reúne os nós em um **cluster**. O comando **kubectl** permite consultar e controlar esse conjunto a partir de qualquer servidor ativo.

```text
Windows ── navegador e monitor de falha
    │
    └── VIP da loja 192.168.0.240
               │
       ┌───────┴───────────────────────────────┐
       │          Cluster K3s                  │
       │  k3s-node1   k3s-node2   k3s-node3    │
       │  Frontend    Frontend    Frontend     │
       │  Backend     Backend     Backend      │
       │  Router      Router      Router       │
       │  MySQL       MySQL       MySQL        │
       │  CoreDNS     CoreDNS     CoreDNS      │
       └───────────────────────────────────────┘
```

Cada nó executa o plano de controle, o etcd e as aplicações. O **etcd** guarda o estado do Kubernetes. O **MySQL** guarda os dados da loja. Um **pod** é a unidade em que o Kubernetes executa um ou mais contêineres. A coluna `NODE` mostra em qual VM cada pod está.

O Docker Desktop será usado para construir as imagens no Windows. Nas VMs, o K3s já inclui o containerd para executá-las. Não rode `docker compose up`, os scripts `lab-cluster.sh` e `lab-mysql.sh` ou o modo `--lab` para este ensaio.

<a id="preparacao"></a>
## 1. Preparar o Windows e as três VMs

### 1.1. Construir as imagens antes de ligar as VMs

**Windows · Git Bash**, aberto na pasta do projeto que contém o README principal. Inicie o Docker Desktop e confira as ferramentas.

```bash
docker info
python --version
curl --version
command -v ssh scp tar
```

Use Python 3.9 ou superior. Se os quatro contêineres do laboratório anterior estiverem rodando, pare-os para liberar RAM antes do build. O comando de parada preserva os contêineres. A retomada do banco após uma parada total pode exigir recuperação no laboratório Docker (APRESENTACAO_KUBERNETES.md#recuperação-de-uma-parada-total-no-laboratório).

```bash
docker ps --filter name=k3s-lab
# Execute a linha abaixo apenas se estiver usando esse laboratório.
docker stop k3s-lab-node1 k3s-lab-node2 k3s-lab-node3 k3s-lab-client
```

Construa as imagens e empacote os scripts, manifestos e os dois arquivos SQL necessários. O pacote deixa de fora o `.env` e as configurações locais do backend.

```bash
unset LAB
bash scripts/images.sh
tar -czf "$HOME/loja-k3s.tgz" scripts k8s database/scripts/init.sql \
  back/demo/src/main/resources/data.sql
ls -lh loja-imagens.tar "$HOME/loja-k3s.tgz"
```

Confirme que os dois arquivos existem e que o build terminou sem erro. Encerre o Docker Desktop pelo ícone próximo ao relógio do Windows.

### 1.2. Escolher os endereços da rede

**Windows · PowerShell** — execute `ipconfig` e procure o adaptador físico que possui gateway. O exemplo usa Ethernet, rede `192.168.0.0/24`, máscara `255.255.255.0` e gateway `192.168.0.1`.

| Equipamento ou serviço | IP de exemplo | Quem configura |
|---|---|---|
| Roteador | 192.168.0.1 | Rede local |
| Windows | 192.168.0.101 | Rede local |
| k3s-node1 | 192.168.0.211 | Ubuntu |
| k3s-node2 | 192.168.0.212 | Ubuntu |
| k3s-node3 | 192.168.0.213 | Ubuntu |
| VIP administrativo da API | 192.168.0.230 | kube-vip |
| VIP de acesso à loja | 192.168.0.240 | kube-vip |

Confirme no roteador que os cinco endereços das VMs e dos VIPs estão livres e fora do intervalo de distribuição automática do DHCP. Se precisar trocar a faixa, ajuste todos os exemplos, inclusive os comandos de teste. **Não atribua os VIPs às placas de rede do Ubuntu.**

### 1.3. Criar as máquinas no VirtualBox

Use [Ubuntu Server 24.04 LTS para AMD64](https://ubuntu.com/download/server) sem interface gráfica. No VirtualBox, selecione **Novo**, escolha a ISO e opte pela instalação manual. Repita para cada máquina.

| Configuração | VM 1 | VM 2 | VM 3 |
|---|---|---|---|
| Nome da VM e hostname do Ubuntu | k3s-node1 | k3s-node2 | k3s-node3 |
| RAM | 4096 MB | 4096 MB | 4096 MB |
| Processadores virtuais | 2 | 2 | 2 |
| Disco dinâmico | 40 GB | 40 GB | 40 GB |
| Adaptador 1 | Bridge | Bridge | Bridge |

As VMs somam 12 GB de RAM. Sobram cerca de 4 GB para Windows, VirtualBox e outros programas. Feche aplicativos pesados. Os discos crescem com o uso. O script de verificação exige pelo menos 25 GiB livres em `/var` em cada Ubuntu.

1. Com a VM desligada, entre em **Configurações → Rede → Adaptador 1**.
2. Habilite a placa, escolha **Placa em modo Bridge**, selecione a Ethernet física usada pelo Windows e marque **Cabo conectado**. Use o mesmo tipo de adaptador nas três VMs.
3. Inicie a VM. Na instalação do Ubuntu, em **Network configuration**, selecione a interface, depois **Edit IPv4 → Manual**.
4. Preencha **Subnet** com `192.168.0.0/24`, **Address** com o IP da VM, **Gateway** com `192.168.0.1` e **Name servers** com o DNS da rede ou `1.1.1.1,8.8.8.8`. Salve.
5. Use o disco virtual da VM. Confira o espaço da partição raiz. Se usar LVM, ajuste o volume raiz para aproveitar o espaço disponível.
6. Defina o hostname da tabela, crie o usuário `italo` com senha própria e marque **Install OpenSSH server**. Se usar outro usuário, ajuste os comandos de SSH e SCP.
7. Conclua a instalação, remova a ISO se solicitado e reinicie. Faça três instalações independentes para que cada VM tenha identidade própria.

### 1.4. Verificar a rede e transferir os arquivos

**Em cada Ubuntu**, pelo console do VirtualBox, execute os comandos abaixo. Confirme hostname e IP diferentes e acesso à internet.

```bash
hostname
ip -br addr
ip route
sudo apt update
sudo apt install -y curl openssh-server openssl ca-certificates iproute2 iputils-ping
sudo systemctl enable --now ssh
ping -c 3 192.168.0.1
ping -c 3 192.168.0.211
ping -c 3 192.168.0.212
ping -c 3 192.168.0.213
curl -I https://get.k3s.io
```

Anote o nome da interface exibida na rota `default`. Os exemplos usam `enp0s3`. O kube-vip usa um nome único de interface nas três VMs, então confira se ele coincide. Consulte os requisitos de rede e firewall da Etapa 3 (ETAPA3_CLUSTER.md) se houver bloqueios.

**Windows · Git Bash**, na raiz do projeto, transfira os arquivos. Na primeira conexão, confira a identidade da VM antes de aceitar a chave SSH. Digite a senha do usuário Ubuntu quando solicitado.

```bash
for ip in 192.168.0.211 192.168.0.212 192.168.0.213; do
  scp "$HOME/loja-k3s.tgz" loja-imagens.tar "italo@$ip:~/" || break
done
```

Abra três abas no terminal do Windows. Execute uma linha em cada aba e mantenha-as identificadas.

```bash
ssh italo@192.168.0.211
ssh italo@192.168.0.212
ssh italo@192.168.0.213
```

**Em cada sessão SSH**, extraia o pacote e confira os requisitos. A partir de agora, ao abrir outra sessão Ubuntu, volte à pasta com `cd ~/loja`.

```bash
mkdir -p ~/loja
cd ~/loja
tar -xzf ~/loja-k3s.tgz
hostname
df -h /var
case "$(hostname -s)" in
  k3s-node1) IP=192.168.0.211 ;;
  k3s-node2) IP=192.168.0.212 ;;
  k3s-node3) IP=192.168.0.213 ;;
  *) echo "Confira o hostname da VM" ;;
esac
NODE_IP="${IP:?Confira o hostname}" GATEWAY=192.168.0.1 NET_IFACE=enp0s3 \
  bash scripts/preflight-node.sh
```

**Ponto de controle** — espere `RESULTADO: preflight OK.` nas três máquinas. Se uma falhar, corrija o item indicado antes de instalar o K3s.

<a id="cluster"></a>
## 2. Instalar o K3s pela primeira vez

### 2.1. Criar o primeiro servidor e o VIP administrativo

**Somente no Node 1**, execute um comando de cada vez. O primeiro script cria o cluster com etcd e mostra o token de entrada. Não publique esse token nem o inclua nas capturas da apresentação.

```bash
cd ~/loja
sudo NODE_IP=192.168.0.211 API_VIP=192.168.0.230 FLANNEL_IFACE=enp0s3 \
  bash scripts/k3s-server-1.sh
sudo kubectl get nodes -o wide
```

Quando o primeiro servidor estiver `Ready`, instale o kube-vip. Ele permite que outro servidor assuma um endereço virtual quando o anunciante atual cai.

```bash
sudo API_VIP=192.168.0.230 VIP_INTERFACE=enp0s3 \
  VIP_RANGE=192.168.0.240-192.168.0.240 \
  bash scripts/install-kube-vip.sh
curl -ksS -w '\nHTTP %{http_code}\n' https://192.168.0.230:6443/ping
```

Espere HTTP 200. Para consultar novamente o token, execute no Node 1:

```bash
sudo cat /var/lib/rancher/k3s/server/node-token
```

### 2.2. Adicionar os outros dois servidores

**Node 2** — cole o token quando solicitado. O terminal oculta os caracteres durante a digitação.

```bash
cd ~/loja
read -rsp "Token do cluster: " TOKEN
echo
sudo NODE_IP=192.168.0.212 API_VIP=192.168.0.230 K3S_TOKEN="$TOKEN" \
  FLANNEL_IFACE=enp0s3 bash scripts/k3s-server-join.sh
unset TOKEN
```

**Node 3** — após a entrada do Node 2, use o mesmo token.

```bash
cd ~/loja
read -rsp "Token do cluster: " TOKEN
echo
sudo NODE_IP=192.168.0.213 API_VIP=192.168.0.230 K3S_TOKEN="$TOKEN" \
  FLANNEL_IFACE=enp0s3 bash scripts/k3s-server-join.sh
unset TOKEN
```

### 2.3. Testar a infraestrutura antes da aplicação

**Node 1**

```bash
sudo kubectl get nodes -o wide
sudo APP_VIP=192.168.0.240 bash scripts/deploy-smoke-test.sh
sudo API_VIP=192.168.0.230 APP_VIP=192.168.0.240 \
  bash scripts/validate-cluster.sh
```

Espere três linhas com status `Ready` e papéis `control-plane,etcd`. Abra [http://192.168.0.240](http://192.168.0.240) pelo **Windows**. Nesta fase aparece uma mensagem de teste com o pod e o nó que responderam.

**Se você está estudando, este é um bom momento para pausar.** O Kubernetes e os dois VIPs já estão funcionando. O próximo passo instala a loja. Depois de publicar a loja, use a validação da Etapa 6, pois o serviço de teste terá cedido o IP ao frontend.

<a id="loja"></a>
## 3. Instalar o banco e publicar a loja

### 3.1. Banco replicado

**Node 1**, em `~/loja`. Aguarde o sucesso de cada script antes de executar o próximo.

```bash
sudo bash scripts/install-mysql-operator.sh
sudo bash scripts/deploy-mysql-cluster.sh
sudo bash scripts/migrate-schema.sh
sudo bash scripts/validate-mysql-cluster.sh
sudo kubectl -n lojadb get innodbcluster,pods,pvc -o wide
```

O Operator administra as instâncias. O Router encaminha as gravações ao primário. Os volumes persistentes (PVCs) guardam os dados de cada membro. Sem o `.env`, os scripts geram credenciais para o laboratório e as armazenam em Secrets. Guarde os dados administrativos em local privado.

**Ponto de controle** — espere o cluster `lojadb` em estado `ONLINE`, com três membros online, três Routers prontos e três PVCs vinculados. Para acompanhar em outra aba, use `sudo kubectl -n lojadb get pods -w`. Pressione Ctrl+C para parar de assistir.

### 3.2. Entregar as imagens ao containerd

**Em cada VM**, importe o arquivo copiado do Windows. As três máquinas precisam das duas imagens para iniciar os pods.

```bash
sudo ctr --address /run/k3s/containerd/containerd.sock -n k8s.io images import ~/loja-imagens.tar
sudo ctr --address /run/k3s/containerd/containerd.sock -n k8s.io images ls -q | grep loja-
```

Confirme as tags `loja-backend:apresentacao` e `loja-frontend:apresentacao` em cada servidor.

### 3.3. Implantar e testar a loja

**Node 1**, uma vez para o cluster inteiro:

```bash
cd ~/loja
sudo bash scripts/deploy.sh
sudo kubectl -n lojadb get pods -o wide
sudo APP_VIP=192.168.0.240 bash scripts/publish.sh
sudo APP_VIP=192.168.0.240 bash scripts/validate.sh
```

A implantação distribui o DNS, carrega o catálogo e cria três cópias de cada aplicação. A publicação libera o VIP do serviço de teste e o entrega ao frontend. Abra [a loja](http://192.168.0.240) no Windows e confira o catálogo.

```text
Navegador → VIP da loja → Nginx → Angular
                            └── /api/ → Spring Boot → Router → MySQL primário
                                                                   ├── secundário
                                                                   └── secundário
```

O frontend pode continuar exibindo a página enquanto o MySQL elege outro primário. Por isso a apresentação verifica também login, leitura e gravação.

<a id="teste"></a>
## 4. Reproduzir o teste de falha do professor

### 4.1. Mostrar o estado inicial

**Em qualquer VM ativa**, mostre ao professor os nós, a coluna `NODE` dos pods, o papel `PRIMARY` do MySQL e o campo `HOLDER` do lease `kubevip-frontend`.

```bash
sudo kubectl get nodes -o wide
sudo kubectl -n lojadb get pods -o wide -L mysql.oracle.com/cluster-role
sudo kubectl -n lojadb get svc,innodbcluster,lease
```

Explique que a regra de anti-afinidade usa o hostname para impedir duas cópias do mesmo componente no mesmo nó. O etcd e o grupo MySQL mantêm maioria com dois dos três servidores.

### 4.2. Criar um dado e iniciar o monitor

1. **Navegador do Windows** — abra o VIP, registre um cliente fictício, faça login, adicione um produto ao carrinho e finalize o pedido. Anote o número e confira a lista de pedidos. Use apenas dados de teste, pois a loja usa HTTP.
2. **PowerShell do Windows**, na raiz do projeto, inicie o ensaio abaixo. O monitor precisa ficar fora das VMs para continuar funcionando quando qualquer uma delas desligar.

```powershell
python -u scripts/ensaio.py --vip 192.168.0.240
```

O script cria outra conta de teste pela API, autentica o cliente e mostra o ID. Ele monitora a página enquanto aguarda a escolha do nó. **Ainda não pressione Enter.**

Se quiser mostrar também o monitor simples do enunciado, abra outro **Git Bash no Windows** e execute:

```bash
while true; do
  printf '%s ' "$(date +%T)"
  curl -s -o /dev/null -m 2 -w '%{http_code}\n' http://192.168.0.240/
  sleep 1
done
```

### 4.3. Derrubar uma VM e comprovar a continuidade

1. Com os três nós saudáveis, escolha **uma** VM. Na apresentação, deixe o professor escolher.
2. No VirtualBox, use **Fechar → Desligar a máquina** para simular uma queda abrupta. Não salve o estado. Pressione Enter no terminal Python no instante da queda.
3. Mantenha a VM desligada. O script agenda 61 verificações, do segundo 0 ao 60. `200` indica resposta HTTP bem-sucedida e `000` indica falha de comunicação. A amostra de 60 s precisa retornar a página da loja pelo mesmo IP.
4. Espere o script exibir o login e a leitura do ID anterior, o cadastro com HTTP 201 e a leitura de um segundo ID. Se aparecer erro, anote o horário e o código. A página sozinha não comprova a recuperação da API.
5. Ainda com a VM desligada, atualize o navegador, faça login com o cliente manual, abra o pedido antigo e finalize outro pedido. Confira se ambos aparecem. Se perdeu o SSH do Node 1, use o Node 2 ou 3 para consultar o cluster.
6. Registre as evidências antes de religar a VM. Não inclua tokens ou senhas nas capturas.

### 4.4. Religar e mostrar a recomposição

Inicie a VM no VirtualBox. Em um servidor sobrevivente, acompanhe os comandos abaixo, um de cada vez. Ctrl+C encerra cada acompanhamento.

```bash
sudo kubectl get nodes -w
sudo kubectl -n lojadb get pods -o wide -w
```

Uma réplica pode ficar `Pending` enquanto o terceiro nó está fora. Quando ele voltar, espere os três servidores `Ready` e o banco com três membros `ONLINE`. No Node 1:

```bash
cd ~/loja
sudo kubectl -n lojadb get innodbcluster
sudo APP_VIP=192.168.0.240 bash scripts/validate.sh
sudo bash scripts/replicas.sh
```

O último script compara os IDs e e-mails dos clientes criados pelo ensaio Python diretamente nas três instâncias. Confira os pedidos manuais na loja. **Só teste o próximo nó quando a recomposição terminar.**

| VM desligada | HTTP aos 60 s | Pedido antigo visível | Nova gravação confirmada | Três réplicas após retorno |
|---|---|---|---|---|
| k3s-node1 | | | | |
| k3s-node2 | | | | |
| k3s-node3 | | | | |

<a id="uso-diario"></a>
## 5. Ligar e desligar no dia a dia

### Ligar um cluster já instalado

1. Inicie as três VMs no VirtualBox. O K3s é um serviço do Ubuntu e normalmente inicia com a VM.
2. Em cada VM, consulte `sudo systemctl is-active k3s`. Se estiver parado, use `sudo systemctl start k3s`. Se falhar, examine `sudo journalctl -u k3s -n 60 --no-pager`.
3. No Node 1, rode os comandos abaixo. Para um ambiente com a loja já publicada, aguarde a validação antes de abrir o VIP.

```bash
cd ~/loja
sudo kubectl get nodes -o wide
sudo kubectl -n lojadb get innodbcluster,pods
sudo APP_VIP=192.168.0.240 bash scripts/validate.sh
```

Não reinstale o K3s, não refaça os joins e não recrie o serviço de teste. Se parou antes de implantar a loja, retome na primeira etapa ainda pendente.

### Desligar para liberar a RAM

Encerre o monitor com Ctrl+C e aguarde o término das gravações. Em cada VM, execute:

```bash
sudo shutdown -h now
```

Aguarde o VirtualBox indicar que todas estão desligadas. Parar apenas o serviço K3s mantém a VM e sua memória alocadas. Reserve o desligamento abrupto para os testes de falha.

<a id="diagnostico"></a>
## 6. Diagnóstico

| Sintoma | Onde começar |
|---|---|
| Windows não acessa a VM | Confira Bridge, placa física, cabo conectado, `ip -br addr` e `sudo systemctl status ssh`. |
| API não responde antes dos joins | No Node 1, confira `sudo kubectl -n kube-system get pods,lease -o wide`, a interface e a disponibilidade do VIP administrativo. |
| `ErrImageNeverPull` | Identifique o nó na coluna `NODE` e repita a importação das imagens nele. |
| VIP pendente ou página de teste antiga | Confira `sudo kubectl get svc -A`. O único IP do pool precisa estar no Service `lojadb/frontend` após a publicação. |
| Página funciona, mas o login falha | Confira `sudo kubectl -n lojadb logs deploy/backend --tail=40`, o estado do MySQL e `sudo kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide`. |
| Windows fica muito lento | Confira a memória no Gerenciador de Tarefas, feche o Docker Desktop e programas pesados. Dentro das VMs, use `free -h` e `sudo kubectl top pods -A`. |

### Se o banco ficar OFFLINE após desligar todas as VMs

Este caso é diferente da queda de um único nó. Espere o retorno dos três servidores e consulte `sudo kubectl -n lojadb get pods,innodbcluster,pvc`. Se houver apenas um membro fora ou o grupo estiver em recuperação, aguarde a recomposição e consulte o guia do banco (ETAPA4_BANCO.md). Não apague os volumes.

Somente se os três pods MySQL estiverem acessíveis e o grupo inteiro continuar `OFFLINE`, faça primeiro uma simulação no **Node 1**. A função abaixo usa o kubectl da VM e envia a senha pelo terminal de entrada do MySQL Shell.

```bash
sudo -v
mysql_grupo() {
  { sudo kubectl -n lojadb get secret lojadb-root -o jsonpath='{.data.rootPassword}' | base64 -d; echo; } |
    sudo kubectl -n lojadb exec -i lojadb-2 -c sidecar -- mysqlsh --py --passwords-from-stdin \
      -h lojadb-2.lojadb-instances.lojadb.svc.cluster.local -u root -p -e "$1"
}
mysql_grupo 'dba.reboot_cluster_from_complete_outage("lojadb", {"dryRun":True})'
```

Prossiga somente se o MySQL Shell confirmar três membros OFFLINE e concluir a simulação sem conflitos de transações, erros de conexão ou indicação de outro membro mais atualizado. Caso contrário, interrompa e investigue. Não use recuperação forçada.

```bash
mysql_grupo 'dba.reboot_cluster_from_complete_outage("lojadb")'
sudo kubectl -n lojadb get innodbcluster
sudo kubectl -n lojadb rollout status deploy/lojadb-router --timeout=360s
```

Espere três membros ONLINE e refaça a validação da Etapa 6.

## 7. Checklist para o campus

- [ ] Cada VM está em um computador físico diferente e os três servidores estão em Bridge na mesma rede.
- [ ] A rede do campus foi conferida antes da instalação. Os IPs, VIPs e interfaces dos exemplos foram adaptados à rede usada pelo grupo.
- [ ] Os três nós estão Ready, com os papéis de control plane e etcd, e executam pods da aplicação.
- [ ] Há uma réplica de cada componente em cada nó. O grupo sabe explicar a anti-afinidade e o quórum.
- [ ] O navegador e o monitor ficam em um cliente que continuará ligado durante a falha.
- [ ] O mesmo VIP responde aos 60 segundos, o pedido antigo permanece e um novo pedido é confirmado com uma máquina desligada.
- [ ] O nó voltou e a distribuição dos pods e os dados foram conferidos.
- [ ] O repositório público inclui os manifestos, scripts e instruções de instalação, sem credenciais.

Para revisar as decisões de arquitetura e os resultados obtidos no laboratório Docker, consulte o roteiro de apresentação (APRESENTACAO_KUBERNETES.md). Preencha a tabela deste guia com as medições feitas nas VMs.
