> **Arquivo histórico.** Esta versão usava scripts e manifestos removidos. Para instalar e apresentar a loja hoje, siga o [README atual](../../README.md).

# Etapa 3 — Cluster k3s HA do zero (3 servidores, etcd embutido e kube-vip)

Este guia monta o cluster Kubernetes de alta disponibilidade da Etapa 3:

- **3 máquinas**, cada uma rodando `k3s server` (**control plane + etcd embutido + worker**);
- **IPs fixos** na mesma rede L2;
- **VIP do plano de controle** (`API_VIP`) para a API do Kubernetes, com failover via kube-vip;
- **VIP único de acesso ao sistema** (`APP_VIP`) para Services `LoadBalancer`, alocado pelo `kube-vip-cloud-provider`;
- **ServiceLB do k3s desabilitado** (e Traefik desabilitado) para não conflitar com o kube-vip;
- teste de fumaça com 3 réplicas, uma por nó, e teste de queda de um nó com indisponibilidade bem abaixo de 60 s.

> **Requisito do PDF sobre VMs:** o enunciado aceita máquinas físicas ou virtuais, mas diz que **VMs só valem se cada uma estiver em uma máquina física diferente**. Na apresentação no campus, use 3 máquinas físicas ou 3 VMs em 3 hosts físicos distintos, com a interface de rede em **modo bridge**, na mesma rede L2. O Wi-Fi do campus não tem garantia de funcionamento; leve um roteador (ou compartilhe a rede 5 GHz do celular) e evite redes com isolamento de clientes, pois kube-vip usa ARP na camada 2.

> **Escopo:** esta etapa entrega a infraestrutura do cluster e um teste de fumaça (`smoke-web`). O sistema completo (frontend, backend e banco replicado) entra nas etapas seguintes do trabalho.

---

## 1. Arquitetura e decisões

```text
                        mesma rede L2 (bridge)
   +------------------+   +------------------+   +------------------+
   | k3s-node1        |   | k3s-node2        |   | k3s-node3        |
   | 192.168.1.11     |   | 192.168.1.12     |   | 192.168.1.13     |
   | k3s server       |   | k3s server       |   | k3s server       |
   | control-plane    |   | control-plane    |   | control-plane    |
   | etcd embutido    |   | etcd embutido    |   | etcd embutido    |
   | worker (kubelet) |   | worker (kubelet) |   | worker (kubelet) |
   | kube-vip (DaemonSet nos 3 nos)               |
   +------------------+   +------------------+   +------------------+
             \                    |                    /
              +--------- VIPs na mesma sub-rede ------+
              |                                       |
      API_VIP 192.168.1.100                  APP_VIP 192.168.1.240
      (plano de controle / kubectl)          (único acesso ao sistema)
```

### Dois VIPs, papéis diferentes

| VIP | Endereço padrão | Uso | Quem gerencia |
|---|---|---|---|
| **API VIP** | `192.168.1.100` | Endpoint do plano de controle (`https://192.168.1.100:6443`): usado pelos `join`s dos nós 2 e 3 e por qualquer `kubectl` externo. | kube-vip em modo control-plane + leader election (`plndr-cp-lock`). |
| **APP VIP** | `192.168.1.240` | **Único endereço de acesso ao sistema** (o VIP exigido pelo PDF). Fica no `status.loadBalancer.ingress` do Service `etapa3/smoke-web` (e, nas próximas etapas, do frontend). | kube-vip em modo services + `kube-vip-cloud-provider` com pool de 1 IP no ConfigMap `kubevip` (`range-global`). |

O PDF pede **um único endereço (VIP) de acesso ao sistema**: esse endereço é o **APP VIP** (`192.168.1.240`). O API VIP (`192.168.1.100`) é interno do plano de controle e não é usado para acessar a aplicação.

Separar os dois VIPs evita que o failover do plano de controle e o failover do Service da aplicação fiquem presos ao mesmo lease/nó.

### Versões fixadas

| Componente | Versão |
|---|---|
| k3s / Kubernetes | `v1.37.4+k3s1` (Kubernetes `v1.37.4`, etcd embutido, containerd `2.3.8-k3s1`) |
| kube-vip | `v1.3.2` (`ghcr.io/kube-vip/kube-vip:v1.3.2`) |
| kube-vip-cloud-provider | `v0.0.13` (`ghcr.io/kube-vip/kube-vip-cloud-provider:v0.0.13`) |
| Imagem do teste de fumaça | `nginx:1.29-alpine` |
| Cliente do laboratório Docker | `curlimages/curl:8.16.0` |

---

## 2. Especificação das VMs e endereçamento

### Dimensionamento sugerido (por VM)

| VM | vCPU | RAM | Disco SSD | Sistema | Função |
|---|---|---|---|---|---|
| `k3s-node1` | 2 | 4 GiB | 30 GiB | Ubuntu Server 24.04 LTS | k3s server (control plane + etcd + worker), inicia o cluster com `--cluster-init` |
| `k3s-node2` | 2 | 4 GiB | 30 GiB | Ubuntu Server 24.04 LTS | k3s server (control plane + etcd + worker), entra via API VIP |
| `k3s-node3` | 2 | 4 GiB | 30 GiB | Ubuntu Server 24.04 LTS | k3s server (control plane + etcd + worker), entra via API VIP |
| **Total** | **6** | **12 GiB** | **90 GiB** | | |

Requisitos de hardware: cada VM precisa de pelo menos 2 vCPU, ~4 GiB de RAM e ~30 GiB de disco; o preflight (`preflight-node.sh`) valida isso.

### Rede padrão (ajustável)

| Item | Valor padrão |
|---|---|
| Sub-rede | `192.168.1.0/24` |
| Gateway | `192.168.1.1` |
| `k3s-node1` | `192.168.1.11/24` |
| `k3s-node2` | `192.168.1.12/24` |
| `k3s-node3` | `192.168.1.13/24` |
| API VIP (control plane) | `192.168.1.100` |
| APP VIP (acesso ao sistema) | `192.168.1.240` |
| Interface | `eth0` (ou `ens18`/`enp0s3` — veja `ip -br link`) |

> **Importante:** todos os scripts aceitam variáveis de ambiente (`NODE_IP`, `API_VIP`, `APP_VIP`, `GATEWAY`, `CIDR`, `NET_IFACE`, `FLANNEL_IFACE`, `VIP_INTERFACE`, `VIP_RANGE`). Se a rede do campus for outra (ex.: `192.168.0.0/24` ou `10.0.0.0/24`), troque os valores de forma consistente em todos os comandos. Os VIPs devem estar **fora da faixa DHCP** do roteador (ou reservados) e livres na rede, na mesma sub-rede L2 dos três nós. Confira antes com `ping`/`arping`.

### Como criar as 3 VMs

Crie 3 VMs com Ubuntu Server 24.04 LTS, 2 vCPU, 4 GiB de RAM, disco de 30 GiB e adaptador de rede em **modo bridge** (não NAT) na mesma rede do roteador/switch. Cada VM deve ficar em um **host físico diferente**, conforme o PDF.

- **VirtualBox:** Configurações → Rede → Adaptador 1 → "Placa em modo bridge" (escolha a placa física conectada ao roteador).
- **VMware Workstation/Player:** Rede → "Bridged (conectado diretamente à rede física)".
- **Proxmox/KVM:** bridge `vmbr0` ligada à NIC física; não use NAT.
- **Hyper-V:** criar "External Switch" ligado à NIC física (não "Default Switch", que é NAT).

Instale o Ubuntu Server com SSH habilitado. Em seguida, clone este repositório em cada VM (ou pelo menos no node1; os scripts de IP, preflight e join também podem ser copiados por `scp`/`git clone`). Exemplo:

```bash
git clone <URL-DO-SEU-REPOSITORIO> projeto_tp_so
cd projeto_tp_so
```

---

## 3. Arquivos entregues

```text
ETAPA3_CLUSTER.md                         # este guia
k8s/kube-vip/rbac.yaml                    # RBAC do kube-vip
k8s/kube-vip/kube-vip-ds.yaml.tmpl        # DaemonSet kube-vip (placeholders __VIP_INTERFACE__/__API_VIP__)
k8s/kube-vip/cloud-provider.yaml          # kube-vip-cloud-provider v0.0.13
k8s/kube-vip/ip-pool.yaml.tmpl            # ConfigMap kubevip (placeholder __VIP_RANGE__)
k8s/etapa3/smoke-test.yaml                # namespace etapa3, ConfigMap, Deployment 3 réplicas e Service LoadBalancer
scripts/
  lib-cluster.sh                                  # defaults e funções comuns
  configure-static-ip.sh                  # configura IP fixo via netplan (e desativa rede do cloud-init)
  preflight-node.sh                       # checa CPU, RAM, disco, rede, IP e portas
  k3s-server-1.sh                         # instala o node1 com --cluster-init e etcd embutido
  k3s-server-join.sh                      # entra com node2/node3 como server via API VIP
  install-kube-vip.sh                     # aplica RBAC, DaemonSet, cloud-provider e pool de VIPs
  deploy-smoke-test.sh                    # aplica o teste de fumaça e confirma o APP VIP
  validate-cluster.sh                     # validação completa do cluster e dos VIPs
  test-failover.sh                        # teste de failover automatizado (app + API VIP)
  lab-cluster.sh                           # laboratório funcional em Docker (sem VMs)
evidence/etapa3/
  validacao-cluster.txt                   # saída da validação completa no laboratório
  failover-app-vip.txt                    # queda do nó dono do APP VIP (VIP migra em 9 s)
  failover-node1-api-vip.txt              # queda do nó dono do API VIP (API migra em 8 s)
```

---

## 4. Passo a passo do zero (nas 3 VMs)

Todos os comandos abaixo rodam como `root` (via `sudo`). Execute na ordem.

### 4.1. Configurar o IP fixo em cada VM

Em cada VM, descubra a interface e aplique o IP fixo correspondente. O script faz backup dos arquivos netplan existentes, desativa a configuração de rede do cloud-init (para o DHCP não voltar após reboot), grava `/etc/netplan/99-etapa3-static.yaml` e aplica com `netplan apply`.

```bash
# Descubra a interface (ex.: eth0, ens18, enp0s3)
ip -br link

# No node1 (repita trocando NODE_IP para .12 e .13 nas outras VMs)
sudo NODE_IP=192.168.1.11 NET_IFACE=eth0 GATEWAY=192.168.1.1 CIDR=24 \
  bash scripts/configure-static-ip.sh
```

A sessão SSH para o IP antigo cai ao aplicar; reconecte no novo IP (`ssh usuario@192.168.1.11`). Se a sua interface tiver outro nome, use `NET_IFACE=<nome>`; se a rede for outra, ajuste `GATEWAY`/`CIDR`/`DNS`.

Valide o preflight em cada VM (troque `NODE_IP`):

```bash
NODE_IP=192.168.1.11 bash scripts/preflight-node.sh
```

Preflight OK esperado: Linux, >= 2 vCPU, >= ~4 GiB RAM, >= ~25 GiB livres em `/var`, `curl` e `ip` presentes, IP fixo configurado na interface, gateway respondendo (aviso se ICMP bloqueado) e portas `6443/2379/2380/10250` livres.

> A partir daqui, clone/tenha o repositório no node1 (os scripts de kube-vip/deploy leem `k8s/` do próprio repositório). Nos nodes 2 e 3 basta o script de join.

### 4.2. Instalar o node1 (primeiro k3s server com etcd embutido)

No **node1**:

```bash
sudo NODE_IP=192.168.1.11 API_VIP=192.168.1.100 FLANNEL_IFACE=eth0 \
  bash scripts/k3s-server-1.sh
```

O script instala o k3s `v1.37.4+k3s1` com:

- `--cluster-init` (cria o cluster com etcd embutido);
- `--node-ip=192.168.1.11 --advertise-address=192.168.1.11`;
- `--tls-san=192.168.1.100` (o certificado da API inclui o API VIP);
- `--disable=servicelb` e `--disable=traefik`;
- tempos de detecção de nó morto ajustados para cumprir os 60 s:
  `--kubelet-arg=node-status-update-frequency=5s`,
  `--kube-controller-manager-arg=node-monitor-period=5s`,
  `--kube-controller-manager-arg=node-monitor-grace-period=20s`,
  `--kube-apiserver-arg=default-not-ready-toleration-seconds=30`,
  `--kube-apiserver-arg=default-unreachable-toleration-seconds=30`;
- `--flannel-iface=eth0` (ou a interface informada);
- `--write-kubeconfig-mode=644`.

Ao final ele imprime o **token** (`sudo cat /var/lib/rancher/k3s/server/node-token`). Guarde o valor `K10...::server:...`.

Se quiser um token fixo (opcional; em produção prefira deixar o k3s gerar), exporte `K3S_TOKEN=<token>` antes de rodar o script.

### 4.3. Instalar o kube-vip no node1 ANTES dos joins

Ainda no **node1**, com o k3s recém-instalado e antes de entrar com os nodes 2 e 3:

```bash
sudo API_VIP=192.168.1.100 VIP_INTERFACE=eth0 \
  VIP_RANGE=192.168.1.240-192.168.1.240 \
  bash scripts/install-kube-vip.sh
```

O script renderiza os templates (`k8s/kube-vip/`) e aplica:

1. `rbac.yaml` (ServiceAccount, ClusterRole e binding do kube-vip);
2. `kube-vip-ds.yaml` (DaemonSet `kube-vip-ds` em `kube-system`, em modo control-plane + services, ARP, leader election e service election, com `leaseDuration=5s`, `renewDeadline=3s`, `retryPeriod=1s`, imagem `v1.3.2`);
3. `cloud-provider.yaml` (Deployment `kube-vip-cloud-provider` `v0.0.13`);
4. ConfigMap `kubevip` em `kube-system` com `range-global: 192.168.1.240-192.168.1.240`.

Ele aguarda o lease `kube-system/plndr-cp-lock` ser assumido e testa `https://192.168.1.100:6443/ping` (deve retornar HTTP 200).

> Por que instalar o kube-vip antes dos joins? Porque os nodes 2 e 3 entram usando `--server https://192.168.1.100:6443`. O API VIP já precisa estar ativo e anunciado por ARP no node1 para que os joins funcionem — e isso também comprova o VIP do plano de controle desde o início.

### 4.4. Entrar com os nodes 2 e 3 como k3s servers

Obtenha o token no node1:

```bash
sudo cat /var/lib/rancher/k3s/server/node-token
```

No **node2** (troque `NODE_IP` para `192.168.1.12`):

```bash
sudo NODE_IP=192.168.1.12 API_VIP=192.168.1.100 \
  K3S_TOKEN='K10...::server:...' FLANNEL_IFACE=eth0 \
  bash scripts/k3s-server-join.sh
```

No **node3** (troque `NODE_IP` para `192.168.1.13`):

```bash
sudo NODE_IP=192.168.1.13 API_VIP=192.168.1.100 \
  K3S_TOKEN='K10...::server:...' FLANNEL_IFACE=eth0 \
  bash scripts/k3s-server-join.sh
```

O join usa `--server https://192.168.1.100:6443` (API VIP) e as **mesmas flags** do node1 (`--disable=servicelb`, `--disable=traefik`, `--tls-san=192.168.1.100` e os tempos de detecção de nó morto). Versão fixada: `v1.37.4+k3s1`.

Aguarde os 3 nós ficarem `Ready`:

```bash
kubectl get nodes -o wide
# ou, se necessário:
sudo kubectl --kubeconfig /etc/rancher/k3s/k3s.yaml get nodes -o wide
```

Saída esperada: 3 linhas `Ready`, todas com papéis `control-plane,etcd` e versão `v1.37.4+k3s1`.

### 4.5. Implantar o teste de fumaça e validar o cluster

No **node1**:

```bash
sudo APP_VIP=192.168.1.240 bash scripts/deploy-smoke-test.sh
```

Esse script aplica `k8s/etapa3/smoke-test.yaml` (namespace `etapa3`, ConfigMap do nginx, Deployment `smoke-web` com 3 réplicas e anti-affinity obrigatória + topology spread, e Service `smoke-web` do tipo `LoadBalancer` com `externalTrafficPolicy: Local`), aguarda o rollout, aguarda o `kube-vip-cloud-provider` alocar `192.168.1.240`, confere a anotação `kube-vip.io/vipHost` e testa `http://192.168.1.240/` (HTTP 200).

Depois rode a validação completa (recomendado no node1):

```bash
sudo bash scripts/validate-cluster.sh
```

A validação verifica e retorna código 0 apenas se tudo estiver OK:

- 3 nós registrados, 3 `Ready` e 3 com papel `control-plane`;
- 3 nós com papel `etcd` (`node-role.kubernetes.io/etcd`) e `kubectl get --raw='/readyz?verbose'` reportando `[+]etcd ok` e `[+]etcd-readiness ok`;
- DaemonSet `kube-vip-ds` com 3/3 pods prontos e `kube-vip-cloud-provider` 1/1;
- lease `plndr-cp-lock` com holder (API VIP ativo);
- **zero** pods `svclb-*` (ServiceLB do k3s desabilitado) e **zero** objetos do Traefik;
- Service `smoke-web` `LoadBalancer` com VIP único `192.168.1.240`, anotação `kube-vip.io/vipHost` preenchida, 3/3 réplicas prontas, 3 pods Running em 3 nós diferentes e EndpointSlice com 3 endpoints;
- `GET http://192.168.1.240/` -> 200 e `GET https://192.168.1.100:6443/ping` -> 200 (o `/version` anônimo retorna 401 por padrão no k3s; por isso a checagem usa `/ping`).

> Em uma máquina externa (fora do cluster), teste também:
> ```bash
> curl -i http://192.168.1.240/
> curl -sk https://192.168.1.100:6443/ping
> ```
> O primeiro deve responder `200` com `ok pod=... node=...`; o segundo deve responder `pong`/200.

### 4.6. Teste de falha (monitoramento 1 req/s e queda de um nó)

O monitor precisa rodar em uma **máquina fora do cluster** (outro PC na mesma rede L2), pois o nó que pode ser desligado não pode ser o mesmo que monitora. O script segue o formato do PDF (horário + código HTTP, 1 requisição por segundo):

```bash
bash scripts/test-failover.sh --monitor 192.168.1.240 300
# Saída: "HH:MM:SS 200" ou "HH:MM:SS 000"; ao final mostra
# um resumo das falhas e da maior indisponibilidade.
```

Durante o monitoramento, em outra janela/terminal, **desligue uma das VMs** (de preferência a que está anunciando o APP VIP; veja com):

```bash
kubectl -n etapa3 get service smoke-web \
  -o go-template='{{index .metadata.annotations "kube-vip.io/vipHost"}}{{"\n"}}'
```

Depois de 60 s, o `test-failover.sh --monitor` deve continuar recebendo `200` (na prática o VIP migra em poucos segundos, como mostrado na seção 7). Para conferir o cluster com um nó fora:

```bash
kubectl get nodes
kubectl -n etapa3 get pods -o wide
```

Religue a VM ao final e confirme que ela volta a `Ready` e que os 3 pods voltam a ficar distribuídos um por nó:

```bash
kubectl get nodes -o wide
kubectl -n etapa3 get pods -o wide
sudo bash scripts/validate-cluster.sh
```

Para automatizar o teste com comandos de derrubar/religar (por exemplo, via SSH/`poweroff` ou no laboratório Docker):

```bash
# Execute de uma máquina FORA do cluster; DOWN_CMD/UP_CMD podem ser comandos SSH.
API_VIP=192.168.1.100 APP_VIP=192.168.1.240 \
DURATION=120 DOWN_AT=15 UP_AT=75 LIMIT=60 \
DOWN_CMD='ssh root@192.168.1.11 "poweroff -f"' \
UP_CMD='echo "religue a VM manualmente"' \
bash scripts/test-failover.sh 192.168.1.240
```

> O `test-failover.sh` mede a maior indisponibilidade consecutiva do APP VIP (e do API VIP, se `API_VIP` estiver definido) e retorna código 2 se passar de `LIMIT`. Para a apresentação, o mais fiel ao PDF é usar `test-failover.sh --monitor` e desligar a máquina fisicamente ou pela tomada/console.

---

## 5. ServiceLB do k3s x kube-vip: por que e como evitamos o conflito

O k3s já vem com dois componentes que disputariam o papel de "balanceador" se ficassem ativos:

1. **ServiceLB (Klipper LoadBalancer / `svclb`)**: por padrão, o k3s cria pods DaemonSet `svclb-<serviço>-*` em todos os nós para cada Service `LoadBalancer`, usando `hostPort` (80/443/etc.) e publicando o IP do nó. Se o kube-vip também anuncia um VIP para o mesmo Service, os dois disputam portas/tráfego e o VIP pode não funcionar ou oscilar.
2. **Traefik (ingress controller padrão)**: além do Ingress, o k3s cria um Service `LoadBalancer` para o Traefik. Com o pool de VIPs do kube-vip-cloud-provider limitado a um único IP (`192.168.1.240`), o Traefik poderia pegar esse VIP antes do Service da aplicação, e o usuário acabaria caindo no Traefik em vez da aplicação.

**O que foi feito para eliminar o conflito:**

- `--disable=servicelb` **nos três k3s servers** (`k3s-server-1.sh` e `k3s-server-join.sh`), garantindo que nenhum pod `svclb-*` seja criado;
- `--disable=traefik` nos três servers, evitando que o Traefik consuma o VIP único (nas etapas seguintes o Ingress pode ser reabilitado com outro VIP/pool, se necessário);
- o **kube-vip** fica responsável por todo o tráfego L2/VIP:
  - modo control-plane: anuncia o **API VIP** `192.168.1.100` com leader election (`plndr-cp-lock`, lease de 5 s);
  - modo services: observa Services `LoadBalancer`, elege um nó líder por Service (`svc_election`) e adiciona o VIP na interface (`ARP`);
- o **kube-vip-cloud-provider** apenas aloca o endereço do pool (`ConfigMap kubevip` em `kube-system`, `range-global: 192.168.1.240-192.168.1.240`) e atualiza `status.loadBalancer.ingress`; o kube-vip propriamente dito anunciou o VIP;
- o Service de teste usa `externalTrafficPolicy: Local`: o kube-proxy entrega a requisição somente a pods locais do nó que está segurando o VIP. Quando um nó cai, o kube-vip move o VIP para outro nó que já tem uma réplica local saudável, sem tentar alcançar o pod do nó morto enquanto o `EndpointSlice` não é atualizado (com `Cluster` isso gerava `000` intermitentes por até ~70 s no nosso teste anterior; com `Local` a queda ficou em ~9 s);
- a validação (`validate-cluster.sh`) falha se encontrar qualquer pod `svclb-*` ou qualquer objeto `traefik` no cluster.

**Não usamos MetalLB** nesta etapa: o kube-vip já resolve o VIP do plano de controle e o VIP de Services em um único componente com ARP/Leases, sem mais um controller para manter e sem conflito com o ServiceLB (que está desabilitado).

---

## 6. Como o limite de 60 s é atendido

O orçamento de tempo tem duas partes:

1. **Migração do VIP de aplicação (kube-vip service election)**: lease de 5 s, renovação a cada 3 s, retry de 1 s. Quando o nó líder do Service morre, o lease expira em ~5 s e outro nó assume o VIP e responde ARP. Como o Service usa `externalTrafficPolicy: Local` e cada nó tem uma réplica local (anti-affinity obrigatória + topology spread), o novo nó já tem pod saudável para atender.
2. **Detecção de nó morto pelo Kubernetes**: `kubelet` atualiza status a cada 5 s; o controller-manager avalia a cada 5 s e marca `NotReady` após 20 s de silêncio; as tolerations padrão de `not-ready`/`unreachable` caem de 300 s para 30 s, permitindo reagendar pods rapidamente. Os três servers usam exatamente as mesmas flags para a decisão ser consistente quem quer que seja o líder.

O teste de fumaça garante 3 réplicas em 3 nós diferentes já na configuração (`requiredDuringSchedulingIgnoredDuringExecution` + `topologySpreadConstraints` com `maxSkew: 1` e `whenUnsatisfiable: DoNotSchedule`). Com um nó desligado, restam 2 réplicas saudáveis nos outros 2 nós (uma por nó), o suficiente para o serviço continuar no ar. O kube-controller-manager/scheduler recria o pod que faltou; com anti-affinity obrigatória ele só consegue alocar em um nó livre, então nos 2 nós sobreviventes permanece 1 pod por nó (o terceiro pod fica Pending até o nó voltar, ou é recriado no nó que voltou) — o VIP continua sendo servido pelos nós com pods locais.

---

## 7. Evidências dos testes realizados (laboratório Docker)

### Limitação do ambiente de desenvolvimento

Esta máquina de desenvolvimento (Windows, sem hipervisor instalado e sem privilégios de administrador para instalar VirtualBox/Hyper-V/QEMU) **não permitiu criar 3 VMs literais**. Para validar de forma funcional e reproduzível antes da apresentação, foi usado o laboratório Docker `scripts/lab-cluster.sh`: 3 containers privilegiados rodando a mesma imagem/versão do k3s (`rancher/k3s:v1.37.4-k3s1`), na rede bridge `k3s-lab-net` (`172.30.0.0/24`), usando os mesmos manifestos e scripts de validação/failover do repositório.

| Item | Valor no laboratório Docker | Valor nas VMs de produção |
|---|---|---|
| Nós | containers `k3s-lab-node1/2/3` em `172.30.0.11/.12/.13` | 3 VMs em `192.168.1.11/.12/.13` |
| API VIP | `172.30.0.100` | `192.168.1.100` |
| APP VIP | `172.30.0.240` | `192.168.1.240` |
| Cliente de teste | container `k3s-lab-client` em `172.30.0.50` (fora do cluster) | outro PC na mesma rede L2 |

> **Transparência:** o teste em Docker é um laboratório funcional (mesmos binários, flags, manifests, leases, ARP dentro da bridge e failover), **não substitui** as 3 máquinas/VM em hosts físicos diferentes em modo bridge exigidas pelo PDF. Antes da apresentação no campus, execute o passo a passo da seção 4 nas 3 VMs/máquinas reais e rode o `test-failover.sh --monitor` de um PC externo. A rede bridge do Docker isola o L2 dentro do host; em VMs bridge reais o ARP do VIP funciona na rede física do roteador.

### Comandos para reproduzir o laboratório

```bash
# Sobe rede, node1 (cluster-init), kube-vip, joins via API VIP, teste de fumaça e valida
bash scripts/lab-cluster.sh up

# Validação completa (3 nós Ready, etcd saudável, kube-vip 3/3, sem svclb/Traefik, VIPs 200)
bash scripts/lab-cluster.sh validate

# Failover: derruba o nó dono do APP VIP, mede app/API e religa
bash scripts/lab-cluster.sh failover

# Failover mirando um nó específico (ex.: node1, dono do API VIP)
DURATION=105 DOWN_AT=15 UP_AT=65 bash scripts/lab-cluster.sh failover k3s-node1

# Remove containers e rede do laboratório
bash scripts/lab-cluster.sh down
```

O `lab-cluster.sh` exporta `MSYS_NO_PATHCONV=1` para funcionar também no Git Bash do Windows sem mangling de caminhos em `docker exec`.

### Resultados obtidos

1. **Cluster saudável** — `evidence/etapa3/validacao-cluster.txt`:
   - 3 nós `Ready`, papéis `control-plane,etcd`, versão `v1.37.4+k3s1`;
   - 3 nós com papel etcd e `/readyz?verbose` com `[+]etcd ok` e `[+]etcd-readiness ok`;
   - `kube-vip-ds` 3/3 pods `Running`, `kube-vip-cloud-provider` 1/1, lease `plndr-cp-lock` ativo;
   - **0** pods `svclb-*` e **0** objetos Traefik;
   - Service `smoke-web` `LoadBalancer` com External-IP `172.30.0.240` (VIP único), anotação `kube-vip.io/vipHost` preenchida, 3 pods Running em 3 nós diferentes, EndpointSlice com 3 endpoints;
   - `GET http://172.30.0.240/` -> `200 (ok pod=... node=...)`;
   - `GET https://172.30.0.100:6443/ping` -> `200`.

2. **Queda do nó dono do APP VIP (`k3s-node3`)** — `evidence/etapa3/failover-app-vip.txt`:
   - antes: `vipHost` do Service era `k3s-node3`; o teste executou `docker kill k3s-lab-node3` (equivale a desligar abruptamente a máquina) e religou depois;
   - respostas: `app=200` até a queda, 2 amostras `app=000`, depois `app=200` contínuo;
   - **maior indisponibilidade do APP VIP: 9 s** (limite 60 s) — `RESULTADO: dentro do limite`;
   - **API VIP: 0 falhas** durante a queda (o API VIP continuou em `k3s-node1`);
   - após religar: `k3s-node3` voltou a `Ready`, 3 pods Running em 3 nós, `kube-vip-ds` 3/3, `vipHost` do APP VIP migrou para `k3s-node2`, validação completa OK.

3. **Queda do nó dono do API VIP (`k3s-node1`)** — `evidence/etapa3/failover-node1-api-vip.txt`:
   - teste executou `docker kill k3s-lab-node1` (holder do lease `plndr-cp-lock`) e religou depois;
   - **APP VIP: 0 falhas** (continuou sendo servido por `k3s-node2`);
   - **API VIP: maior indisponibilidade de 8 s** (`api=000` em 2 amostras, depois `api=200` via `/ping`);
   - após religar: 3 nós `Ready`, lease `plndr-cp-lock` em `k3s-node3`, 3 pods Running em 3 nós, validação completa OK.

Observações sobre a medição no laboratório Docker: cada `curl` do host é executado dentro do container cliente via `docker exec`, então o intervalo efetivo entre amostras ficou em ~2 s (no PC externo com `test-failover.sh --monitor` as requisições são locais a ~1/s). A indisponibilidade reportada é o tempo entre a primeira falha e a primeira resposta 200, portanto é uma medida conservadora. Os horários nos logs são do relógio local da máquina de teste.

---

## 8. Solução de problemas

| Sintoma | Causa provável / o que verificar |
|---|---|
| `configure-static-ip.sh` perde o SSH | Esperado ao trocar o IP; reconecte no novo IP. O script faz backup dos arquivos netplan em `/root/netplan-backup-etapa3-*`. |
| IP fixo volta para DHCP após reboot | O script já cria `/etc/cloud/cloud.cfg.d/99-etapa3-disable-network-config.cfg`; verifique se o cloud-init não sobrescreveu `/etc/netplan` e se só existe o `99-etapa3-static.yaml`. |
| Preflight falha em disco/RAM/CPU | Ajuste a VM para 2 vCPU, 4 GiB RAM e 30 GiB (o PDF exige 3 máquinas; recursos menores podem causar instabilidade). |
| `install-kube-vip.sh` não responde `https://<API_VIP>:6443/ping` | Veja `kubectl -n kube-system logs ds/kube-vip-ds --tail=100` e `kubectl -n kube-system get lease plndr-cp-lock -o yaml`. Confira `VIP_INTERFACE` (deve existir na VM), se o IP `API_VIP` não está em uso por outro equipamento (`ping`/`arping` antes) e se a rede está em bridge (ARP na mesma L2). Em `kubectl -n kube-system get pods -o wide`, o pod do kube-vip do nó líder deve estar `Running` e a interface do nó deve ter `<API_VIP>/32`. |
| Join dos nodes 2/3 falha em `https://<API_VIP>:6443` | O kube-vip precisa estar instalado e com o API VIP ativo no node1 **antes** dos joins (seção 4.3). Verifique conectividade L2 entre as VMs (`ping 192.168.1.11`, `ping 192.168.1.100`) e se o token é o mesmo de `/var/lib/rancher/k3s/server/node-token`. |
| Node fica `NotReady` ou não entra no etcd | Confira `journalctl -u k3s -n 100 --no-pager` no nó; verifique relógio (NTP), conectividade nas portas 6443/2379/2380/10250/8472 entre os nós e se as flags dos 3 servers são iguais (`/etc/rancher/k3s/config.yaml` ou `systemctl cat k3s`). |
| Service `LoadBalancer` fica com `<pending>` | Veja `kubectl -n kube-system logs deployment/kube-vip-cloud-provider --tail=100` e o ConfigMap `kubevip` (`kubectl -n kube-system get cm kubevip -o yaml`). Deve ter `range-global: 192.168.1.240-192.168.1.240`; se o pool tiver mais de um IP, outro Service pode consumir o `.240`. |
| `http://<APP_VIP>/` não responde | Confira se o pod está no nó que anuncia o VIP (`kubectl -n etapa3 get svc smoke-web -o yaml` → `kube-vip.io/vipHost`), se o kube-vip adicionou `<APP_VIP>/32` na interface desse nó (`ip -br addr`), se não há firewall/ufw bloqueando ou ARP proxy no roteador, e se o `vipHost` tem um pod local `Running` (com `externalTrafficPolicy: Local`). Teste também `curl -v` de outro PC da mesma rede L2. |
| Aparecem pods `svclb-*` | Algum server foi instalado sem `--disable=servicelb`. Verifique as flags nos 3 nós e remova/reinstale o k3s conforme necessário; a validação acusa isso como falha. |
| Traefik aparece consumindo o VIP | Idem: os 3 servers precisam de `--disable=traefik` (ou, se quiser usar Traefik depois, crie um pool/faixa de VIPs separada e um Service próprio). |
| `k3s etcdctl` não existe | O k3s `v1.37.4` não expõe esse subcomando na imagem/binário. Use a validação oficial: `node-role.kubernetes.io/etcd` nos 3 nós + `kubectl get --raw='/readyz?verbose'` (`[+]etcd ok` e `[+]etcd-readiness ok`). Se tiver o binário `etcdctl` instalado, o `validate-cluster.sh` também o utiliza automaticamente com os certificados do k3s. |
| Docker Desktop para durante o laboratório | Reinicie o Docker Desktop e use `docker start k3s-lab-client k3s-lab-node1 k3s-lab-node2 k3s-lab-node3`. O comando `up` recria o ambiente. |
| `k3s` já instalado ao rodar o script | Os scripts de instalação recusam sobrescrever uma instalação existente; use `FORCE=1` apenas se for reinstalar de propósito. Para remover o k3s de uma VM: `/usr/local/bin/k3s-uninstall.sh` (como root) em cada nó. |

---

## 9. Limpeza / reinício

- **Laboratório Docker:** `bash scripts/lab-cluster.sh down` remove os containers `k3s-lab-*` e a rede `k3s-lab-net`.
- **VMs:** para refazer do zero, remova o k3s em cada VM com `/usr/local/bin/k3s-uninstall.sh` e, se quiser, restaure o netplan a partir de `/root/netplan-backup-etapa3-*`.
