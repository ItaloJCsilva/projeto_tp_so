# TechHard no Kubernetes

**Roteiro de gravação de 6 a 8 minutos**  
IFPE Campus Paulista · Tópicos Especiais em Sistemas Operacionais

## Antes de começar

O enunciado prevê apresentação no campus, escolha do nó pelo professor e uma máquina física por VM. Confirme se o professor aceita o vídeo com três VMs no mesmo computador. Apresente essa configuração como ensaio de falha de uma VM.

1. Deixe o PowerPoint e o VirtualBox abertos. No Windows, coloque o navegador e o monitor HTTP lado a lado. Use o relógio com segundos visíveis. Grave 15 segundos de teste para conferir o som e a leitura do terminal.
2. No navegador, use apenas [o IP virtual da loja](http://192.168.0.240/). Prepare uma conta fictícia com senha exclusiva para o teste. Confira a tela **Meus pedidos**. Não exiba senhas, tokens, arquivos de configuração privados nem dados pessoais.
3. Tenha uma sessão SSH em uma VM que ficará ligada e outra de reserva. Autentique o sudo antes da gravação. Abra o Git Bash do Windows fora do SSH para o monitor.
4. Antes de simular uma falha, confira o estado do cluster com os comandos abaixo. Com algum nó indisponível, adie o desligamento. Evite qualquer segunda falha até a recuperação completa.

## 0:00 a 0:50 · Slides 1 e 2

> Professor, esta é a TechHard, uma loja de eletrônicos. Vou fazer uma compra, desligar uma das máquinas e verificar se consigo consultar o pedido e fazer outro pelo mesmo endereço. Usei três máquinas virtuais Debian 13 no VirtualBox, no mesmo computador. Se esse computador parar, as três VMs param juntas.

**Mostre o VirtualBox e o terminal SSH de um Debian.** Execute uma linha de cada vez.

```bash
sudo kubectl get nodes -o wide
sudo kubectl -n loja get pods -o wide -L mysql.oracle.com/cluster-role
sudo kubectl -n loja get deploy,innodbcluster,pvc
sudo kubectl -n loja get svc frontend
sudo kubectl -n loja get lease kubevip-frontend
```

> Cada VM executa o K3s como servidor, participa do plano de controle e do etcd e também roda as aplicações. Na coluna NODE, dá para ver uma cópia de cada componente por máquina. A regra de antiafinidade usa o nome do nó para impedir que duas réplicas do mesmo componente fiquem juntas.

Confira os três nós **Ready**, frontend, backend e Router **3/3**, MySQL **ONLINE** com três membros e volumes **Bound**. O Job preparar-banco concluído pode aparecer como **Completed**. Se quiser mostrar a regra, abra os manifestos em `k8s` e destaque `replicas`, `instances`, `podAntiAffinity` e `kubernetes.io/hostname`.

## 0:50 a 1:55 · Slides 3 a 5

> O Angular exibe a loja. Quando eu confirmo uma compra, o Nginx encaminha a requisição para a API Spring Boot. Ela se conecta ao MySQL Router, que direciona a gravação para o banco primário. O grupo replica o pedido entre as instâncias.
>
> O cliente usa o endereço 192.168.0.240. O kube-vip escolhe qual nó anuncia esse endereço. O MySQL escolhe o primário em uma eleição separada. Os dois papéis podem ficar em máquinas diferentes.

Leia **HOLDER** e **PRIMARY** na saída atual. Na verificação inicial, ambos estavam no debian1. Se mudaram, cite os valores que o terminal mostra agora. Abra [a consulta do catálogo](http://192.168.0.240/api/produtos?size=1) e mostre que a resposta traz um produto e o total do catálogo em `totalElements`.

## 1:55 a 3:15 · Slide 6 e primeira compra

> O limite de instabilidade é de 60 segundos. Para testar a persistência, vou conferir o número e o valor de um pedido. Para testar uma nova gravação, vou concluir outra compra com uma VM desligada.

Passe para o navegador. Grave sem cortes até mostrar os dois pedidos. Entre na loja pelo VIP e escolha um produto disponível. No carrinho, clique em **Finalizar pedido**. No menu do usuário, abra **Meus pedidos**. Leia o número e o total em voz alta e clique em **Sair**.

## 3:15 a 4:45 · Monitor e queda de uma VM

No **Git Bash do Windows**, execute o monitor do enunciado. Mantenha o endereço, o horário e o resultado visíveis.

```bash
while true; do
  printf '%s ' "$(date +%T)"
  curl --noproxy '*' -s -o /dev/null -m 2 -w '%{http_code}\n' http://192.168.0.240/
  sleep 1
done
```

> Cada linha mostra o horário de uma tentativa. O código 200 indica que a página respondeu. O código 000 indica que o curl não obteve uma resposta HTTP. Vou manter o mesmo endereço durante todo o teste.

Após várias respostas 200, mostre qual VM o professor escolheu. Se a escolha for sua, prefira a que aparece em **HOLDER** para demonstrar a troca do responsável pelo VIP. Confirme que está monitorando pelo Windows.

No VirtualBox, desligue **só a VM escolhida** para simular a queda. Mostre a VM desligada e marque a hora. Deixe os outros dois nós ligados. Não corte nem acelere a gravação. Cada consulta pode esperar até dois segundos e o laço pausa um segundo. Meça pelo relógio, sem contar linhas.

Durante o minuto, na sessão SSH de um nó ativo, rode os comandos abaixo. Mantenha o monitor visível.

```bash
sudo kubectl get nodes
sudo kubectl -n loja get lease kubevip-frontend
sudo kubectl -n loja get pods -o wide -L mysql.oracle.com/cluster-role
```

> Vou conferir quem anuncia o endereço agora e quem recebe as gravações. Se a máquina que caiu não exercia um desses papéis, ele pode continuar no mesmo nó.

## 4:45 a 6:15 · Comprovar leitura e gravação

1. Aos 60 segundos, mostre o código HTTP pelo VIP. Se houve interrupção, informe o intervalo observado. Se não apareceu erro, diga que o monitor não detectou interrupção.
2. Com a VM ainda desligada, atualize o navegador e entre novamente com a mesma conta. Em **Meus pedidos**, confira se o número, os itens e o total do pedido anterior coincidem.
3. Finalize uma compra diferente. Recarregue **Meus pedidos** e mostre os dois números. Mostre que a VM continua desligada.

**Fala para usar se os três critérios passarem**

> Aqui estão os dois pedidos da mesma conta. O primeiro manteve o número e o valor. Acabei de registrar o segundo com duas máquinas ativas. O monitor mostrou HTTP 200 no mesmo endereço dentro do prazo.

Se a indisponibilidade ultrapassar 60 segundos, o pedido sumir ou a nova compra falhar, mostre qual etapa falhou. O HTTP 200 da página sozinho não comprova a gravação. Preserve o registro e religue a VM antes de tentar outro teste.

## 6:15 em diante · Recuperação e encerramento

Ligue novamente a VM no VirtualBox. Mostre a recuperação automática pelo terminal. O tempo pode variar.

```bash
sudo kubectl get nodes
sudo kubectl -n loja get deploy,innodbcluster
sudo kubectl -n loja get pods -o wide -L mysql.oracle.com/cluster-role
```

Quando os três nós estiverem **Ready**, o MySQL tiver três membros online e os componentes voltarem a **3/3**, mostre o resultado e encerre o monitor com **Ctrl+C**. Se algo continuar pendente, informe o estado observado.

## Registro do ensaio

| Evidência | Valor observado |
|---|---|
| VM desligada e hora da queda | |
| Responsável pelo VIP antes e depois | |
| MySQL primário antes e depois | |
| Tempo até HTTP 200 e código aos 60 segundos | |
| Número e total do primeiro pedido | |
| Número e total do segundo pedido | |
| Três nós e três membros do MySQL recuperados | |

**Entrega da disciplina**  
Confira se o repositório público contém os manifestos atuais e o README com a instalação e a explicação das réplicas, do banco e do VIP. Não publique as credenciais. Os critérios estão nas páginas 1 e 2 do [enunciado](../Projeto-Kubernetes-texto.pdf).
