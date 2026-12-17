# projeto_tp_so

E-commerce de eletrônicos e hardware. O projeto completo (MySQL 8 + backend Spring Boot com Java 21 + frontend Angular) pode ser executado via Docker Compose. Para isso, consulte o [DOCKER_README.md](DOCKER_README.md). Para o trabalho de alta disponibilidade com **3 máquinas, k3s, MetalLB e MariaDB Galera**, use o guia [KUBERNETES_DEPLOY.md](KUBERNETES_DEPLOY.md).

As instruções abaixo cobrem o desenvolvimento local (banco via Docker e backend via Maven).

## Kubernetes HA (3 máquinas)

O cluster do trabalho tem três nós, cada um rodando k3s server (control plane + etcd + worker), com:

- 3 réplicas de frontend, backend e banco, uma por nó;
- um único VIP na rede local entregue pelo MetalLB em modo L2;
- MariaDB 11.8 + Galera com quórum 2 de 3 e dados em PVCs locais;
- HPA do backend de 3 a 6 réplicas (mínimo 3);
- testes de queda de pod, de banco e de máquina inteira.

Comece pela seção 1 do [KUBERNETES_DEPLOY.md](KUBERNETES_DEPLOY.md). O guia cobre preparação das máquinas, instalação do k3s, MetalLB, build/import das imagens, deploy, testes, desligamento e recuperação do Galera.

## Estrutura atual

```text
projeto_tp_so/
├── back/demo/                  # Backend Spring Boot 3.5.16 (Spring Security 6)
├── frontend/                   # Frontend Angular 20
├── database/scripts/init.sql   # Schema inicial do banco
├── k8s/                        # Manifestos Kubernetes (Galera, backend, frontend, HPA, MetalLB)
├── scripts/                    # Instalação k3s, deploy, validação e testes
├── loadtest/                   # Script k6 e roteiro de resiliência
├── docker-compose.yml          # MySQL + backend + frontend
├── DOCKER_README.md            # Guia de execução completa via Docker
├── KUBERNETES_DEPLOY.md        # Guia do cluster k3s HA (3 máquinas + MetalLB + Galera)
├── .env.example                # Modelo das variáveis de ambiente
├── .gitignore
└── README.md
```

## Pré-requisitos

- Docker Desktop em execução
- Java 21
- MySQL Workbench (opcional, para visualizar o banco)

## 1. Configurar as variáveis de ambiente

Crie o arquivo `.env` a partir do modelo:

PowerShell:

```powershell
Copy-Item .env.example .env
notepad .env
```

Git Bash/Linux:

```bash
cp .env.example .env
```

Edite o `.env` e troque as senhas:

```properties
MYSQL_ROOT_PASSWORD=uma_senha_forte_para_root
MYSQL_USER=loja
MYSQL_PASSWORD=uma_senha_forte_para_a_aplicacao
MYSQL_PORT=3306
```

O arquivo `.env` está no `.gitignore` e não deve ser commitado. Nenhuma senha fica no código-fonte.

> Se a porta `3306` já estiver ocupada na sua máquina, use `MYSQL_PORT=3307`. O backend e o Workbench devem usar a mesma porta.

## 2. Subir apenas o banco (desenvolvimento local)

Para subir o projeto completo (MySQL + backend + frontend), use o [DOCKER_README.md](DOCKER_README.md).

Para o desenvolvimento local do backend, suba somente o MySQL:

```bash
docker compose up -d mysql
```

Verificar o status:

```bash
docker compose ps
```

Acompanhar a inicialização:

```bash
docker compose logs -f mysql
```

Aguarde a mensagem `ready for connections` e o status `healthy`. O `Ctrl+C` encerra apenas o acompanhamento dos logs, não o container.

O script `database/scripts/init.sql` é executado automaticamente na primeira inicialização, quando o volume está vazio. Ele cria o banco `lojadb` e as tabelas.

## 3. Verificar as tabelas

```bash
docker compose exec mysql mysql -uroot -p -e "USE lojadb; SHOW TABLES;"
```

Informe a senha de `MYSQL_ROOT_PASSWORD` quando solicitado. O resultado esperado é:

```text
+---------------------+
| Tables_in_lojadb    |
+---------------------+
| categoria           |
| item_pedido         |
| pedido              |
| produto             |
| usuario             |
+---------------------+
```

## 4. Conectar com o MySQL Workbench

1. Abra o MySQL Workbench.
2. Clique no botão `+` ao lado de **MySQL Connections**.
3. Preencha:

| Campo | Valor |
|---|---|
| Connection Name | Loja Local |
| Connection Method | Standard (TCP/IP) |
| Hostname | `127.0.0.1` |
| Port | `3306` (ou o valor de `MYSQL_PORT`) |
| Username | `loja` |
| Password | valor de `MYSQL_PASSWORD` do `.env` |
| Default Schema | `lojadb` |

4. Clique em **Test Connection** e depois em **OK**.
5. Se aparecer erro de SSL, configure **SSL Mode** como `Disabled` ou `If Available`, pois é um banco local.

Para administração como root, entre no container do MySQL:

```bash
docker compose exec mysql mysql -uroot -p
```

O usuário `loja` é o usuário da aplicação e tem privilégios apenas no banco `lojadb`.

## 5. Rodar o backend

O backend lê as variáveis `MYSQL_USER`, `MYSQL_PASSWORD` e `MYSQL_PORT` (ou `DB_USER`, `DB_PASS` e `DB_URL`). A forma mais simples é carregar o `.env` no terminal antes de iniciar.

Git Bash:

```bash
set -a
source .env
set +a
```

PowerShell:

```powershell
Get-Content .env | ForEach-Object {
    if ($_ -match '^\s*([^#][^=]+)=(.*)$') {
        [Environment]::SetEnvironmentVariable($matches[1].Trim(), $matches[2].Trim(), "Process")
    }
}
```

Depois:

PowerShell/CMD:

```powershell
cd back/demo
.\mvnw.cmd spring-boot:run
```

Git Bash/Linux:

```bash
cd back/demo
./mvnw spring-boot:run
```

Também é possível executar a classe `DemoApplication` pela IDE, desde que as variáveis de ambiente estejam configuradas na execução.

### Variáveis aceitas pelo backend

| Variável | Obrigatória | Padrão | Descrição |
|---|---|---|---|
| `MYSQL_PORT` | Não | `3306` | Porta do MySQL usada na URL padrão |
| `MYSQL_USER` | Não | `loja` | Usuário do banco |
| `MYSQL_PASSWORD` | Sim* | — | Senha do banco |
| `DB_URL` | Não | `jdbc:mysql://localhost:3306/lojadb?...` | URL JDBC completa; sobrescreve `MYSQL_PORT` |
| `DB_USER` | Não | `loja` | Sobrescreve `MYSQL_USER` |
| `DB_PASS` | Sim* | — | Sobrescreve `MYSQL_PASSWORD` |

\* É necessário informar `MYSQL_PASSWORD` ou `DB_PASS`.

### Logs esperados

```text
HikariPool-1 - Starting...
HikariPool-1 - Added connection com.mysql.cj.jdbc.ConnectionImpl@...
HikariPool-1 - Start completed.
Tomcat started on port 8080 (http) with context path '/'
Started DemoApplication in ... seconds
```

O Hibernate está configurado com `ddl-auto=validate`: ele **não cria** as tabelas, apenas valida se o schema do `init.sql` está compatível com as entidades. Se aparecer `Schema-validation: missing table` ou `wrong column type`, o banco não foi inicializado corretamente.

## 6. Parar e resetar o banco

Parar o MySQL sem apagar os dados:

```bash
docker compose stop mysql
```

Remover os containers mantendo o volume com os dados:

```bash
docker compose down
```

Remover os containers **e apagar todos os dados**:

```bash
docker compose down -v
```

Para recriar o banco do zero:

```bash
docker compose down -v
docker compose up -d mysql
```

O `init.sql` só roda novamente quando o volume é removido.

## 7. Estrutura do banco

| Tabela | Função |
|---|---|
| `categoria` | Categorias dos produtos |
| `usuario` | Clientes e administradores |
| `produto` | Produtos, preços e estoque |
| `pedido` | Pedidos dos clientes |
| `item_pedido` | Itens de cada pedido |

Relacionamentos principais:

- `produto.categoria_id` → `categoria.id`
- `pedido.usuario_id` → `usuario.id`
- `item_pedido.pedido_id` → `pedido.id` (exclusão em cascata)
- `item_pedido.produto_id` → `produto.id`

Restrições relevantes:

- `usuario.email` é `UNIQUE`.
- `senha_hash`, `nome`, `preco`, `estoque`, `quantidade` e chaves estrangeiras são `NOT NULL`.
- `papel` aceita `ADMIN` ou `CLIENTE`.
- `status` aceita `CRIADO`, `CONFIRMADO`, `CANCELADO` ou `CONCLUIDO`.
- `quantidade` deve ser maior que zero.

## 8. Solução de problemas

### Erro de porta 3306 em uso

Se o `docker compose up -d mysql` falhar com `port is already allocated`, existe outro MySQL usando a porta. Verifique:

```powershell
netstat -ano | findstr :3306
```

Opções:

1. Parar o serviço MySQL local em `services.msc`.
2. Ou alterar `MYSQL_PORT=3307` no `.env` e usar a porta 3307 no Workbench e no backend.

### Erro `Unknown database` ou URL inesperada

Variáveis `SPRING_DATASOURCE_URL`, `SPRING_DATASOURCE_USERNAME` e `SPRING_DATASOURCE_PASSWORD` têm precedência sobre as configurações do projeto. Se estiverem definidas no ambiente, remova-as:

Git Bash:

```bash
unset SPRING_DATASOURCE_URL SPRING_DATASOURCE_USERNAME SPRING_DATASOURCE_PASSWORD
```

PowerShell:

```powershell
Remove-Item Env:SPRING_DATASOURCE_URL -ErrorAction SilentlyContinue
Remove-Item Env:SPRING_DATASOURCE_USERNAME -ErrorAction SilentlyContinue
Remove-Item Env:SPRING_DATASOURCE_PASSWORD -ErrorAction SilentlyContinue
```

### O `init.sql` não foi executado

Ele só roda quando o volume `mysql_data` está vazio. Execute:

```bash
docker compose down -v
docker compose up -d mysql
```

### Erro de acesso negado

Confira se `MYSQL_PASSWORD` no `.env` é igual à senha usada pela aplicação e se o usuário `loja` foi criado. O usuário é criado pelo container na primeira inicialização.

## 9. API, autenticação e dados iniciais

### Usuário ADMIN inicial

Na primeira execução, o backend cria um usuário `ADMIN` se o e-mail ainda não existir:

| Variável | Padrão (desenvolvimento) |
|---|---|
| `ADMIN_EMAIL` | `admin@loja.com` |
| `ADMIN_PASSWORD` | `Admin@12345` |

Esses valores são apenas para desenvolvimento. Em produção, defina `ADMIN_EMAIL` e `ADMIN_PASSWORD` no ambiente/Secret.

### Novas variáveis do backend

| Variável | Padrão | Descrição |
|---|---|---|
| `JWT_SECRET` | segredo de desenvolvimento (52 bytes) | Chave HS256; mínimo de 32 bytes |
| `JWT_EXPIRATION_MINUTES` | `120` | Validade do token (2 horas) |
| `CORS_ALLOWED_ORIGINS` | `http://localhost:4200` | Origens permitidas, separadas por vírgula |
| `ADMIN_EMAIL` | `admin@loja.com` | E-mail do ADMIN inicial |
| `ADMIN_PASSWORD` | `Admin@12345` | Senha do ADMIN inicial |
| `JPA_SHOW_SQL` | `false` | Habilita o log das queries do Hibernate |

### Dados de exemplo

O arquivo `back/demo/src/main/resources/data.sql` roda a cada inicialização e usa `INSERT IGNORE` com IDs fixos. Ele cria:

- 5 categorias: Placas de Vídeo, Processadores, Memória RAM, SSD e Periféricos.
- 30 produtos com imagem, preço, preço PIX com 10% de desconto e estoque entre 5 e 50.

Como o script só insere IDs que ainda não existem, reinícios não duplicam dados e não repõem o estoque de produtos já cadastrados.

> **Atenção:** se o volume `mysql_data` foi criado antes desta etapa, a constraint `ck_pedido_status` ainda aceita apenas os status antigos. Recrie o banco com `docker compose down -v && docker compose up -d mysql` ou execute:
>
> ```sql
> ALTER TABLE pedido DROP CHECK ck_pedido_status;
> ALTER TABLE pedido MODIFY status VARCHAR(20) NOT NULL DEFAULT 'CRIADO';
> ALTER TABLE pedido ADD CONSTRAINT ck_pedido_status
>     CHECK (status IN ('CRIADO', 'CONFIRMADO', 'CANCELADO', 'CONCLUIDO'));
> ```

### Endpoints

| Método | Rota | Acesso |
|---|---|---|
| `POST` | `/api/auth/register` | Público |
| `POST` | `/api/auth/login` | Público |
| `GET` | `/api/auth/me` | Autenticado |
| `GET` | `/api/categorias` | Público |
| `GET` | `/api/produtos` | Público |
| `GET` | `/api/produtos/{id}` | Público |
| `POST` | `/api/produtos` | `ADMIN` |
| `PUT` | `/api/produtos/{id}` | `ADMIN` |
| `DELETE` | `/api/produtos/{id}` | `ADMIN` |
| `POST` | `/api/pedidos` | Autenticado |
| `GET` | `/api/pedidos/meus` | Autenticado |
| `GET` | `/api/teste/cpu` | Público |
| `GET` | `/actuator/health` | Público |

O catálogo aceita `categoria` (ID), `busca` (nome), `page` (padrão `0`) e `size` (padrão `12`), sempre ordenado por nome.

Erros de validação, recurso não encontrado, conflito, não autenticado e acesso negado usam o mesmo formato:

```json
{ "erro": "mensagem" }
```

Status utilizados: `201` (criação), `204` (exclusão), `400` (validação/regra de negócio/estoque insuficiente), `401` (não autenticado/credenciais inválidas), `403` (sem permissão), `404` (não encontrado) e `409` (e-mail duplicado, conflito de estoque ou registro em uso).

### Exemplos de curl

Os exemplos assumem o backend em `http://localhost:8080`. O `jq` é opcional; sem ele, copie manualmente o campo `token` da resposta do login.

**1. Registrar um cliente**

```bash
curl -i -X POST http://localhost:8080/api/auth/register \
  -H "Content-Type: application/json" \
  -d '{"nome":"Cliente Teste","email":"cliente@teste.com","senha":"Senha@123"}'
```

Resposta esperada: `201 Created` com `id`, `nome`, `email` e `papel` (`CLIENTE`). A senha nunca é retornada.

**2. Fazer login e guardar o token**

```bash
TOKEN=$(curl -s -X POST http://localhost:8080/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"cliente@teste.com","senha":"Senha@123"}' | jq -r .token)

echo "$TOKEN"
```

A resposta contém `token`, `tipo` (`Bearer`), `nome`, `email`, `papel` e `expiraEm`.

**3. Chamar rota protegida sem token (deve retornar 401)**

```bash
curl -i http://localhost:8080/api/pedidos/meus
```

```json
{"erro":"Não autenticado. Envie um token Bearer válido."}
```

**4. Chamar rota protegida com token (deve retornar 200)**

```bash
curl -i http://localhost:8080/api/pedidos/meus \
  -H "Authorization: Bearer $TOKEN"
```

**5. Tentar criar produto como CLIENTE (deve retornar 403)**

```bash
curl -i -X POST http://localhost:8080/api/produtos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"nome":"Produto Teste","preco":100.00,"estoque":1,"categoriaId":1}'
```

```json
{"erro":"Acesso negado. Você não tem permissão para esta operação."}
```

**6. Fazer login como ADMIN e criar um produto (deve retornar 201)**

```bash
ADMIN_TOKEN=$(curl -s -X POST http://localhost:8080/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"admin@loja.com","senha":"Admin@12345"}' | jq -r .token)

curl -i -X POST http://localhost:8080/api/produtos \
  -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "nome": "Placa de Vídeo Teste 8GB",
    "descricao": "Produto criado via API",
    "marca": "Teste",
    "preco": 1999.00,
    "precoPix": 1799.10,
    "estoque": 10,
    "imagemUrl": "https://placehold.co/400x400?text=Produto+Teste",
    "categoriaId": 1
  }'
```

**7. Listar produtos com filtro, busca e paginação**

```bash
curl "http://localhost:8080/api/produtos?categoria=1&busca=rtx&page=0&size=12"
```

**8. Finalizar um pedido como cliente**

```bash
curl -i -X POST http://localhost:8080/api/pedidos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"itens":[{"produtoId":1,"quantidade":2},{"produtoId":13,"quantidade":1}]}'
```

O pedido é gravado com status `CRIADO`, o preço unitário usa o `precoPix` do produto, o total é calculado no servidor e o estoque é baixado na mesma transação. Se o estoque for insuficiente, a resposta é `400` com a quantidade disponível e a solicitada.

**9. Consultar os próprios pedidos**

```bash
curl "http://localhost:8080/api/pedidos/meus" \
  -H "Authorization: Bearer $TOKEN"
```

**10. Consultar categorias e a saúde da aplicação**

```bash
curl http://localhost:8080/api/categorias
curl http://localhost:8080/actuator/health
```


## 10. Teste de carga e resiliência

O teste de carga usa k6 e o HPA do backend. O roteiro completo, já adaptado ao cluster k3s com VIP, está em [loadtest/README.md](loadtest/README.md). O roteiro de falhas de máquina fica na seção 9 do [KUBERNETES_DEPLOY.md](KUBERNETES_DEPLOY.md).

Resumo:

- `k8s/09-hpa.yaml`: HPA do backend (mínimo 3, máximo 6, alvo de 60% de CPU).
- `loadtest/teste.js`: 30 s até 50 VUs, 1 min até 200 VUs e 30 s até 0.
- Thresholds: `http_req_failed < 5%` e `p(95) < 2000 ms`.

```bash
# Com o cluster k3s no ar e o VIP conhecido:
export VIP=$(kubectl -n loja get svc frontend -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
BASE_URL=http://${VIP} k6 run loadtest/teste.js
```
