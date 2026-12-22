# Como gravar a apresentação da loja com três VMs Ubuntu

**Já consegue abrir a loja pelo VIP?** Vá para [preparar a gravação](#gravar). Se ainda não criou as VMs, comece na seção 1. Faça a instalação antes da gravação. O foco do vídeo é mostrar a loja sobrevivendo à queda de um servidor.

> **Confirme o formato com o professor.** O [PDF, páginas 1 e 2](Projeto-Kubernetes-texto.pdf) exige o cluster rodando no campus, cada VM em uma máquina física diferente e a escolha do nó pelo professor. Três VMs no mesmo PC demonstram a falha de uma VM. Se o computador físico desligar, as três param. O PDF não prevê que o vídeo substitua a apresentação.
>
> Mensagem sugerida — “Professor, posso entregar um vídeo do teste com três VMs Ubuntu em modo Bridge no mesmo computador? Vou mostrar os nós, desligar uma VM, monitorar o mesmo IP e comprovar leitura e gravação. Qual nó o senhor prefere que eu desligue? Se precisar, posso gravar os três testes separadamente.”

## 1. Criar as três máquinas no VirtualBox

Use **Ubuntu Server 24.04 LTS de 64 bits**, sem interface gráfica. Baixe a [ISO do Ubuntu Server](https://ubuntu.com/download/server). Você vai usar o navegador e o OBS no Windows.

### Memória do computador

Comece com **2048 MB por VM** para o ensaio solicitado. São 6 GB de RAM configurados nas três VMs do PC de 16 GB. Os [requisitos do K3s](https://docs.k3s.io/installation/requirements) indicam 2 GB e dois núcleos por servidor **antes de contar as aplicações**. O MySQL, o Spring e o próprio Ubuntu também consomem memória. O funcionamento da loja inteira com 2 GB por VM não foi validado.

Se a prioridade é gravar hoje, faça o teste da seção 3 antes de abrir o OBS. Se faltar memória, aumente para 3072 MB por VM e, se necessário, para 4096 MB. Com três VMs de 4 GB, sobram cerca de 4 GB para Windows, VirtualBox e OBS. Feche Docker Desktop, IDEs e outras abas pesadas após gerar as imagens.

### Rede do exemplo

No **PowerShell do Windows**, rode `ipconfig`. Identifique a placa física com gateway. Este exemplo usa Ethernet, máscara `255.255.255.0` e roteador `192.168.0.1`. Se a rede for outra, adapte todos os endereços, inclusive nos comandos de instalação.

| Nome | IP | RAM | Processadores | Disco |
|---|---|---:|---:|---:|
| node1 | 192.168.0.211 | 2048 MB | 2 | 40 GB dinâmico |
| node2 | 192.168.0.212 | 2048 MB | 2 | 40 GB dinâmico |
| node3 | 192.168.0.213 | 2048 MB | 2 | 40 GB dinâmico |
| VIP da loja | 192.168.0.240 | — | — | — |

Confira no roteador se esses quatro IPs estão livres e fora da faixa DHCP. **Não atribua o VIP a nenhuma VM.** O kube-vip vai anunciá-lo na rede. O Windows ficará fora do cluster, como cliente.

### Repita estes passos para node1, node2 e node3

1. Abra **VirtualBox → Novo**. Dê o nome da tabela, escolha a ISO e marque a opção de pular a instalação automática para configurar o Ubuntu manualmente.
2. Escolha **Linux / Ubuntu 64-bit**, 2048 MB de memória, 2 CPUs e um disco VDI de 40 GB com alocação dinâmica. Finalize sem iniciar.
3. Abra **Configurações → Rede → Adaptador 1**. Marque **Habilitar placa de rede**. Escolha **Placa em modo Bridge**, selecione a placa física conectada à internet e marque **Cabo conectado**. Use a mesma placa nas três VMs. Evite os adaptadores virtuais WSL e Host-Only.
4. Clique em **Iniciar**. No instalador, escolha idioma, teclado e Ubuntu Server. Em **Network configuration**, selecione a interface, depois **Edit IPv4 → Manual**. Preencha os campos abaixo, salve e avance.
5. Use o **disco virtual** de 40 GB da VM. Em **Profile setup**, use o nome do servidor da tabela, usuário `italo` e uma senha particular. Marque **Install OpenSSH server**. Finalize e reinicie. Remova a ISO se solicitado.
6. Repita com os outros dois nomes e IPs. Não copie uma VM que já tenha o K3s instalado.

| Campo IPv4 | Valor para node1 |
|---|---|
| Subnet | `192.168.0.0/24` |
| Address | `192.168.0.211` — use `.212` ou `.213` nas outras |
| Gateway | `192.168.0.1` |
| Name servers | DNS da sua rede ou `1.1.1.1,8.8.8.8` |
| Search domains | Deixe vazio |

**No console de cada Ubuntu**, confira os dados da máquina e a comunicação. Cada máquina deve conseguir alcançar as outras duas.

```bash
hostname
ip -br addr
ip route
free -h
ping -c 3 192.168.0.211
ping -c 3 192.168.0.212
ping -c 3 192.168.0.213
sudo systemctl is-active ssh
```

Se o SSH não estiver instalado, rode `sudo apt update && sudo apt install -y openssh-server` e `sudo systemctl enable --now ssh`. Se só houver um IP como `10.0.2.15` em todas as VMs, confira se o adaptador ficou em NAT. Confira também se o roteador permite comunicação entre clientes.

## 2. Colocar a loja no ar

Use a instalação do [README principal](README.md#1-preparar-as-máquinas-e-as-imagens) **das seções 1 a 4**. As VMs já estão criadas. Comece na conferência da interface e dos IPs. Os 4 GB indicados ali são a recomendação para ter folga.

| Onde | O que fazer | Sinal de que terminou |
|---|---|---|
| Windows, Git Bash na raiz do projeto | Conferir a placa em [vip.yaml](k8s/vip.yaml) e o IP em [frontend.yaml](k8s/frontend.yaml). Gerar e copiar os pacotes com os comandos da seção 1. | Cada VM tem `loja-imagens.tar`. O node1 também tem `loja.tar.gz`. |
| Três abas SSH | Na seção 2, instalar o primeiro servidor, juntar os outros dois com o token e importar as imagens em cada VM. | Três nós Ready. |
| node1 | Na seção 3, instalar kube-vip, distribuir o DNS, esperar o Operator e criar o banco. | Três membros ONLINE e Job do catálogo concluído. |
| node1 | Na seção 4, publicar o backend e depois o frontend. | Três réplicas prontas de cada e o VIP em EXTERNAL-IP. |

Se as três VMs já estiverem ligadas e faltar memória para o build, desligue-as pelo Ubuntu antes de iniciar o Docker Desktop. Depois do build, encerre o Docker Desktop, religue as VMs e copie os pacotes. Nunca mostre o token, as credenciais ou o arquivo `.env` no vídeo.

## 3. Ensaiar antes de gravar

**Windows** — abra uma aba por conexão. Rode uma linha em cada aba. Se o node1 cair, você continuará consultando o cluster pelo node2 ou node3.

```bash
ssh italo@192.168.0.211
ssh italo@192.168.0.212
ssh italo@192.168.0.213
```

**Em qualquer Ubuntu com K3s**, rode:

```bash
sudo kubectl get nodes -o wide
sudo kubectl -n loja get pods -o wide -L mysql.oracle.com/cluster-role
sudo kubectl -n loja get deploy,innodbcluster,pvc,svc,lease
sudo kubectl top nodes
sudo kubectl get events -A --sort-by=.lastTimestamp | tail -20
```

Confirme três nós Ready, frontend e backend em `3/3`, três MySQL online, três Routers e três volumes `Bound`. O Job `preparar-banco` deve aparecer como `Completed`. O comando `top` pode demorar a receber métricas. Se falhar, confira `free -h` em cada VM.

**Se aparecerem reinícios contínuos, `OOMKilled`, `MemoryPressure` ou `Insufficient memory`**, investigue com `sudo kubectl -n loja describe pod NOME_DO_POD`. Para aumentar RAM, desligue uma VM com `sudo shutdown -h now`, ajuste **VirtualBox → Configurações → Sistema → Memória base** e ligue-a. Se o cluster já estiver saudável, espere a recomposição antes de mexer na próxima. Não reduza as três réplicas para caber na memória.

No Windows, abra a [loja](http://192.168.0.240/) e a [API do catálogo](http://192.168.0.240/api/produtos?size=1). Confira se um produto aparece na resposta da API. Faça um ensaio com dados fictícios. Se a loja já estiver instalada, não repita os comandos de criação dos Secrets.

<a id="gravar"></a>
## 4. Preparar a gravação no OBS

1. Abra o **OBS Studio no Windows**. Em **Fontes → + → Captura de tela**, selecione o monitor onde vai mostrar as janelas. Uma captura de janela única pode esconder a troca entre o navegador, o terminal e o VirtualBox.
2. Em **Configurações → Vídeo**, comece com 1280 × 720 e 30 FPS. Aumente o tamanho da fonte do terminal e o zoom do navegador. Verifique se o microfone aparece no mixer e se a barra se move ao falar.
3. Deixe o navegador à esquerda e o monitor HTTP à direita. Tenha o VirtualBox e uma aba SSH de um nó que ficará ligado prontos para alternar. Feche notificações e use um navegador sem dados pessoais.
4. Grave 15 segundos de teste. Reproduza e confirme se dá para ouvir sua voz e ler IP, hora, status HTTP e números dos pedidos.
5. Antes da tomada final, limpe os terminais com `clear`. Mantenha a gravação contínua desde a criação do pedido até a nova gravação no banco. **Não corte nem acelere os 60 segundos da falha.**

## 5. Roteiro para falar e mostrar ao professor

### Cena 1 · Apresentação e distribuição

**Mostre** o VirtualBox com as três VMs ligadas. Abra as configurações de uma VM e indique a memória e a placa Bridge. Depois, em uma aba SSH de um nó que permanecerá ligado, execute:

```bash
sudo kubectl get nodes
sudo kubectl -n loja get pods -o wide -L mysql.oracle.com/cluster-role
sudo kubectl -n loja get innodbcluster,pvc,svc,lease
```

**Fala sugerida**

> Professor, neste vídeo estou usando três VMs Ubuntu no mesmo computador. Cada VM roda um servidor K3s com plano de controle, etcd e aplicações. A coluna NODE mostra uma cópia de cada componente por máquina. O navegador e o monitor estão no Windows, fora das VMs.

Abra [backend.yaml](k8s/backend.yaml) e [frontend.yaml](k8s/frontend.yaml). Aponte `replicas: 3`, `requiredDuringSchedulingIgnoredDuringExecution` e `kubernetes.io/hostname`. Em [banco.yaml](k8s/banco.yaml), mostre `instances: 3` e a mesma regra de distribuição.

> A quantidade de réplicas define quantas cópias quero. A anti-afinidade impede duas cópias do mesmo componente no mesmo servidor. O MySQL tem um primário e dois secundários. O Router encaminha as gravações ao primário.

### Cena 2 · Gravação antes da queda

No navegador, mostre a barra de endereço com o VIP. Use **Entrar → Cadastrar**. Na tela **Criar conta**, use um endereço fictício novo e uma senha de teste. Entre, escolha um produto, coloque-o no carrinho e clique em **Finalizar pedido**. Abra **Meus pedidos**, leia o número e o total em voz alta. Clique em **Sair**.

> Este é o pedido que vou procurar depois da falha. Vou sair da conta para precisar fazer uma nova consulta ao servidor.

### Cena 3 · Monitor e desligamento

**Windows · Git Bash**, em uma aba local sem SSH, rode o monitor do PDF. Ajuste o endereço se necessário.

```bash
while true; do
  printf '%s ' "$(date +%T)"
  curl -s -o /dev/null -m 2 -w '%{http_code}\n' http://192.168.0.240/
  sleep 1
done
```

Mostre várias respostas `200`. Use o nó escolhido pelo professor. Se a escolha ficou com você, uma boa demonstração é desligar o nó que aparece como `HOLDER` do lease `kubevip-frontend`. Para testar a eleição do banco em outra rodada, procure a linha `PRIMARY` dos pods MySQL e confira a coluna `NODE`.

1. No VirtualBox, selecione **apenas uma VM** e escolha **Fechar → Desligar a máquina**. Não escolha salvar estado. Deixe as outras duas ligadas.
2. Mostre a VM desligada e diga o horário exato. Inicie um cronômetro ou use o relógio visível no monitor. Se a queda aconteceu às 14:20:10, a marca de 60 segundos é 14:21:10.
3. Deixe o monitor visível por todo o minuto. Em um nó sobrevivente, repita `sudo kubectl get nodes` e `sudo kubectl -n loja get lease`. O Kubernetes pode levar alguns segundos para marcar o nó como `NotReady`.

> O código 200 indica que a página respondeu. O código 000 indica falha de conexão ou timeout. Se o nó que anunciava o IP cair, o kube-vip elege outro anunciante. Com duas máquinas ativas, o grupo ainda tem maioria.

O laço do PDF pausa um segundo depois de cada tentativa. Uma tentativa pode durar até dois segundos. **Meça pelo relógio, não pela quantidade de linhas.** Se não houver interrupção visível, relate isso. Se a instabilidade passar de 60 segundos, registre a falha e investigue antes de repetir.

### Cena 4 · Comprovar leitura e escrita com a VM desligada

**Aos 60 segundos**, mostre o HTTP 200 no mesmo endereço. Mantenha a VM desligada e o monitor rodando.

1. Atualize a loja e entre novamente com o mesmo cliente.
2. Abra **Meus pedidos** e compare o número e o total com o primeiro pedido.
3. Compre outro produto e finalize o segundo pedido.
4. Atualize **Meus pedidos** e mostre os dois números diferentes. Volte ao VirtualBox para mostrar que a VM continua desligada.

> O IP continuou o mesmo. O primeiro pedido está aqui e o segundo foi criado com uma máquina desligada. Assim testei a página, o login, a leitura do dado anterior e uma nova gravação.

Se a página abrir e o login ou o pedido falhar, o teste completo ainda não passou. Mostre o resultado real. O Nginx pode servir a página mesmo quando a API ou o banco está indisponível.

### Cena 5 · Bônus de recuperação

Ligue a VM pelo VirtualBox. **Não reinstale o K3s nem reaplique os manifestos.** No nó sobrevivente, acompanhe:

```bash
sudo kubectl -n loja get pods -o wide -w
```

Quando os pods voltarem, use Ctrl+C nessa aba e rode:

```bash
sudo kubectl get nodes
sudo kubectl -n loja get innodbcluster
sudo kubectl -n loja get pods -o wide -L mysql.oracle.com/cluster-role
```

Mostre os três nós Ready, os três MySQL online, as cópias distribuídas e os dois pedidos no navegador. Pare o monitor HTTP com Ctrl+C.

> A máquina voltou, o cluster recompôs as réplicas e os dois pedidos continuam disponíveis. Os manifestos e as instruções de instalação estão no repositório.

### Prova adicional dos dados nas três instâncias

Com as três instâncias online, você pode consultar diretamente os mesmos dois pedidos em cada MySQL. Em um terminal Ubuntu, troque `12,13` pelos **IDs numéricos reais** mostrados na loja. O comando usa a senha da aplicação sem imprimi-la. Não ative `set -x` nem exiba o conteúdo do Secret.

```bash
sudo -v
for i in 0 1 2; do
  echo "Banco lojadb-$i"
  { sudo kubectl -n loja get secret credenciais-loja -o jsonpath='{.data.DB_PASS}' | base64 -d; echo; } |
    sudo kubectl -n loja exec -i "lojadb-$i" -c sidecar -- \
      mysqlsh --sql --passwords-from-stdin -u loja -p \
      -h "lojadb-$i.lojadb-instances.loja.svc.cluster.local" \
      -e 'SELECT id, total FROM lojadb.pedido WHERE id IN (12,13) ORDER BY id;'
done
```

Compare **duas linhas por servidor**, com os mesmos IDs e totais. Uma consulta vazia ou com erro não comprova replicação. Esse recorte verifica os dois pedidos do vídeo.

## 6. Revisar e enviar

Se fizer as três rodadas, espere a recuperação completa entre elas. Nunca desligue dois nós juntos. Preencha apenas com o que você mediu.

| VM desligada | Hora da queda | Primeiro 200 após a queda | HTTP aos 60 s | ID antigo | ID novo | Voltou a 3/3? |
|---|---|---|---|---|---|---|
| node1 | | | | | | |
| node2 | | | | | | |
| node3 | | | | | | |

- [ ] O vídeo identifica o ambiente real e mostra as três VMs, os nós Ready e os pods distribuídos.
- [ ] A gravação mostra o primeiro pedido, a queda, o monitor e o mesmo VIP aos 60 segundos.
- [ ] A VM permanece desligada durante a consulta e o segundo pedido.
- [ ] O áudio está legível e não aparecem senhas, tokens ou dados pessoais.
- [ ] O repositório público contém os quatro YAMLs e o README atualizado. Confira o link em uma janela anônima.
- [ ] No OBS, clique em **Parar gravação** e localize o arquivo em **Arquivo → Mostrar gravações**. Se precisar de MP4, use a opção de remux do OBS. Reproduza a cópia final.
- [ ] Envie pelo canal combinado com o professor. Se usar um link, conceda acesso de leitura ao professor e confirme a permissão. Inclua o link do repositório.

**Modelo de mensagem para acompanhar a gravação**

> Professor, segue a demonstração da loja em K3s com três VMs Ubuntu em modo Bridge no mesmo computador. O teste de falha começa em [minuto do vídeo]. Desliguei [nó] e, após 60 segundos, observei [resultado]. O pedido anterior era [ID] e o novo pedido foi [ID ou resultado da tentativa]. Vídeo [link]. Repositório [link].
