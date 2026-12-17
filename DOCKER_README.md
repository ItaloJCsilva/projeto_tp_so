# Docker README

Guia para executar o projeto completo com Docker Compose:

```text
MySQL 8  +  backend Spring Boot (Java 21)  +  frontend Angular 20/Nginx
```

> **Importante:** o Docker está bloqueado por segurança nesta máquina.
> Os arquivos foram criados e revisados estaticamente, mas os comandos abaixo
> devem ser executados em uma máquina com Docker Engine/Desktop e Docker Compose v2.

---

## 1. Arquitetura e ordem de inicialização

```text
Navegador
   |
   v
frontend (Nginx, porta 80 no container -> 8081 no host)
   |  /api/*  (proxy reverso)
   v
backend (Spring Boot, porta 8080, somente rede interna)
   |
   v
mysql (MySQL 8, porta 3306, volume nomeado)
```

A ordem é garantida pelo Docker Compose:

1. `mysql` inicia e precisa ficar `healthy` no healthcheck (`mysqladmin ping`).
2. `backend` só inicia depois de `mysql` ficar `healthy`.
3. `backend` também tem healthcheck em `/actuator/health`.
4. `frontend` só inicia depois de `backend` ficar `healthy`.

Assim, o backend nunca sobe antes do banco, e o frontend nunca sobe antes do backend.

O `database/scripts/init.sql` é executado pelo MySQL somente quando o volume está vazio.
O `data.sql` do backend é executado na inicialização da aplicação e usa `INSERT IGNORE`
para não duplicar categorias e produtos.

---

## 2. Arquivos Docker do projeto

| Arquivo | Função |
|---|---|
| `docker-compose.yml` | Orquestra MySQL, backend e frontend, com healthchecks e ordem |
| `back/demo/Dockerfile` | Build multi-stage do backend (Maven/JDK 21 -> JRE 21 Alpine) |
| `back/demo/.dockerignore` | Exclui `target`, configuração local, Git e IDEs do contexto |
| `back/demo/src/main/resources/application-docker.properties` | Configuração do backend no perfil `docker`, baseada em variáveis de ambiente |
| `frontend/Dockerfile` | Build multi-stage do Angular 20 (Node 20 -> Nginx Alpine) |
| `frontend/.dockerignore` | Exclui `node_modules`, `dist`, cache e Git do contexto |
| `frontend/nginx.conf` | Serve o Angular, faz fallback para `index.html` e proxy de `/api/` para `backend:8080` |
| `.env.example` | Modelo das variáveis de ambiente |

> O backend real do projeto fica em `back/demo`, e não em `backend`.
> Por isso o Compose usa `context: ./back/demo`.

---

## 3. Pré-requisitos

- Docker Engine 24+ ou Docker Desktop.
- Docker Compose v2 (`docker compose version`).
- Portas livres no host:
  - `8081`: frontend (configurável em `FRONTEND_PORT`);
  - `3306`: MySQL (configurável em `MYSQL_PORT`).
- Não é necessário ter Java, Maven ou Node instalados na máquina.

---

## 4. Configurar o `.env`

Crie o arquivo `.env` a partir do modelo:

Git Bash/Linux:

```bash
cp .env.example .env
```

PowerShell:

```powershell
Copy-Item .env.example .env
notepad .env
```

Variáveis usadas pelo Compose:

| Variável | Obrigatória | Padrão | Descrição |
|---|---|---|---|
| `MYSQL_ROOT_PASSWORD` | Sim | — | Senha do `root` do MySQL |
| `MYSQL_USER` | Não | `loja` | Usuário da aplicação |
| `MYSQL_PASSWORD` | Sim | — | Senha do usuário da aplicação |
| `MYSQL_PORT` | Não | `3306` | Porta do MySQL no host (publicada em `127.0.0.1`) |
| `FRONTEND_PORT` | Não | `8081` | Porta do frontend no host |
| `JWT_SECRET` | Sim | — | Segredo HS256 com no mínimo 32 bytes |
| `JWT_EXPIRATION_MINUTES` | Não | `120` | Validade do token em minutos |
| `ADMIN_EMAIL` | Não | `admin@loja.com` | E-mail do ADMIN inicial |
| `ADMIN_PASSWORD` | Sim | — | Senha do ADMIN inicial |
| `CORS_ALLOWED_ORIGINS` | Não | `http://localhost:8081` | Origens permitidas pelo backend |
| `JPA_SHOW_SQL` | Não | `false` | Mostra as queries do Hibernate no log |

No Docker Compose, `DB_URL`, `DB_USER` e `DB_PASS` são definidos automaticamente
apontando para o serviço `mysql`:

```text
DB_URL=jdbc:mysql://mysql:3306/lojadb?...
DB_USER=<MYSQL_USER>
DB_PASS=<MYSQL_PASSWORD>
```

Use senhas fortes. O `JWT_SECRET` precisa ter pelo menos 32 bytes; caso contrário,
o backend falha na inicialização com uma mensagem explícita.

> O backend não atualiza a senha de um ADMIN já existente.
> Se você mudar `ADMIN_PASSWORD` depois do primeiro start, o usuário antigo
> continua com a senha anterior. Para recriar, use `docker compose down -v`
> (isso apaga os dados) ou altere a senha diretamente no banco.
>
> O mesmo vale para `MYSQL_PASSWORD` e `MYSQL_ROOT_PASSWORD`: o MySQL cria os
> usuários apenas na primeira inicialização do volume. Se você alterar essas
> variáveis depois, a senha antiga continua valendo no banco. Resete o volume
> (`docker compose down -v`) ou altere a senha diretamente no MySQL.

---

## 5. Subir o projeto

Na raiz do projeto:

```bash
docker compose up -d --build --remove-orphans
```

O primeiro build pode demorar vários minutos, pois baixa imagens, dependências
Maven e pacotes npm. Os builds de backend e frontend acontecem em paralelo,
mas a **ordem de start** é sempre MySQL -> backend -> frontend.

Verifique o status:

```bash
docker compose ps
```

Você deve ver os três serviços, com `mysql`, `backend` e `frontend` em `healthy`.

Acompanhe os logs:

```bash
docker compose logs -f
```

Ou apenas um serviço:

```bash
docker compose logs -f mysql
docker compose logs -f backend
docker compose logs -f frontend
```

O `Ctrl+C` encerra apenas o acompanhamento dos logs; os containers continuam rodando.

A ordem também aparece nos logs e no `docker compose ps`: o `backend` só inicia
depois que o `mysql` fica `healthy`, e o `frontend` só inicia depois que o
`backend` fica `healthy`.

---

## 6. URLs para testar

Com a configuração padrão:

| O que testar | URL |
|---|---|
| Loja (frontend) | http://localhost:8081 |
| Catálogo pela API (via proxy) | http://localhost:8081/api/produtos |
| Categorias | http://localhost:8081/api/categorias |
| Produto por ID | http://localhost:8081/api/produtos/1 |
| Login (POST) | http://localhost:8081/api/auth/login |
| Pedidos do usuário (Bearer) | http://localhost:8081/api/pedidos/meus |
| Health do backend (rede interna) | `docker compose exec backend wget -q -O - http://127.0.0.1:8080/actuator/health` |
| MySQL pelo host | `127.0.0.1:3306`, banco `lojadb`, usuário `loja` |

A API não é publicada diretamente no host por segurança. O acesso é feito pelo
proxy do Nginx em `http://localhost:8081/api/...`.

Exemplos com `curl`:

```bash
curl -i http://localhost:8081/api/produtos
curl -i http://localhost:8081/api/categorias
```

Login do ADMIN (use os valores do seu `.env`):

```bash
curl -i -X POST http://localhost:8081/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"admin@loja.com","senha":"SUA_SENHA_DO_ADMIN"}'
```

A resposta contém `token`, `tipo`, `nome`, `email`, `papel` e `expiraEm`.
Use o token nas rotas protegidas:

```bash
curl -i http://localhost:8081/api/pedidos/meus \
  -H "Authorization: Bearer SEU_TOKEN"
```

Testar o healthcheck do backend por dentro da rede:

```bash
docker compose exec backend wget -q -O - http://127.0.0.1:8080/actuator/health
```

Resultado esperado:

```json
{"status":"UP"}
```

---

## 7. Comandos do dia a dia

| Objetivo | Comando |
|---|---|
| Subir/atualizar | `docker compose up -d --build --remove-orphans` |
| Ver status e saúde | `docker compose ps` |
| Logs de todos | `docker compose logs -f --tail=200` |
| Logs de um serviço | `docker compose logs -f backend` |
| Parar mantendo containers e dados | `docker compose stop` |
| Iniciar após `stop` | `docker compose start` |
| Derrubar mantendo o volume | `docker compose down` |
| Derrubar e apagar os dados | `docker compose down -v --remove-orphans` |
| Resetar tudo do zero | `docker compose down -v --remove-orphans` e depois `docker compose up -d --build` |
| Rebuild sem cache | `docker compose build --no-cache` e depois `docker compose up -d` |
| Rebuild só do backend | `docker compose up -d --build backend` |
| Rebuild só do frontend | `docker compose up -d --build frontend` |
| Recriar containers | `docker compose up -d --force-recreate` |
| Shell do backend | `docker compose exec backend sh` |
| Shell do frontend | `docker compose exec frontend sh` |
| Shell do MySQL | `docker compose exec mysql bash` |
| Validar o Compose | `docker compose config` |
| Ver o volume | `docker volume ls` |
| Remover containers, rede e volume | `docker compose down -v --remove-orphans` |
| Remover também as imagens locais | `docker compose down -v --rmi local --remove-orphans` |

Atenção:

- `docker compose stop` mantém os containers e os dados.
- `docker compose down` remove containers e rede, mas mantém o volume nomeado.
- `docker compose down -v` remove o volume e **apaga todos os dados**.
- Depois de `down`, use `up -d`; o comando `start` só funciona depois de `stop`.
- O `init.sql` só roda novamente quando o volume é removido.

### Acessar o MySQL

```bash
docker compose exec mysql mysql -uroot -p
```

Digite a senha de `MYSQL_ROOT_PASSWORD` quando solicitado. Dentro do console:

```sql
SHOW DATABASES;
USE lojadb;
SHOW TABLES;
SELECT COUNT(*) FROM produto;
```

Também é possível usar o MySQL Workbench:

| Campo | Valor |
|---|---|
| Host | `127.0.0.1` |
| Porta | valor de `MYSQL_PORT` (padrão `3306`) |
| Usuário | `loja` |
| Senha | valor de `MYSQL_PASSWORD` |
| Schema | `lojadb` |

> O usuário `root` é acessível de dentro do container:
> `docker compose exec mysql mysql -uroot -p`.
> A partir do host, use o usuário `loja`.

---

## 8. Como a ordem MySQL -> backend -> frontend é garantida

O `docker-compose.yml` usa healthchecks e `depends_on` com condição:

```yaml
mysql:
  healthcheck:
    test: ["CMD-SHELL", "mysqladmin ping -h 127.0.0.1 -uroot -p\"$$MYSQL_ROOT_PASSWORD\" --silent"]

backend:
  depends_on:
    mysql:
      condition: service_healthy
  healthcheck:
    test: ["CMD", "wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/actuator/health"]

frontend:
  depends_on:
    backend:
      condition: service_healthy
```

`depends_on` sozinho espera apenas o container iniciar. Com
`condition: service_healthy`, o Compose espera o healthcheck passar.
Isso é o que impede o backend de subir antes do banco e o frontend de subir
antes da API.

Os três serviços usam `restart: unless-stopped`.

---

## 9. Segurança e tamanho das imagens

- **Backend multi-stage:** o estágio de build usa `maven:3.9.16-eclipse-temurin-21`;
  a imagem final usa `eclipse-temurin:21.0.13_9-jre-alpine` e contém apenas o JRE e o jar.
- **Frontend multi-stage:** o build usa `node:24.24.0-alpine`; a imagem final usa
  `nginx:1.30.9-alpine` e contém apenas o Nginx e os arquivos estáticos.
- **Sem ferramentas de build na imagem final:** não há Maven, JDK completo,
  Node, npm, `node_modules`, código-fonte ou cache de build.
- **Backend não-root:** o processo roda com o usuário `app`, criado no Dockerfile.
- **Segredos fora da imagem:** o `application.properties` local é ignorado pelo
  Docker; o container usa `application-docker.properties` com placeholders.
  `DB_PASS`, `JWT_SECRET` e `ADMIN_PASSWORD` são obrigatórios e falham cedo se
  não forem informados.
- **Menor exposição de rede:** o MySQL é publicado apenas em `127.0.0.1` no host,
  o backend não é publicado e somente o frontend fica acessível na porta 8081.
- **Nginx:** `server_tokens off`, cabeçalhos de segurança, sem listagem de diretórios.
- **`.dockerignore`:** exclui `target`, `node_modules`, `dist`, `.git`, IDEs e
  configurações locais, reduzindo o contexto e evitando vazamento de arquivos.

Para produção, além disso:

- use um gerenciador de segredos (não o `.env`);
- troque todas as senhas padrão e gere um `JWT_SECRET` aleatório com 32+ bytes;
- coloque TLS na frente do frontend (Ingress/Proxy);
- não exponha o MySQL publicamente;
- use um banco gerenciado;
- execute scan de vulnerabilidades nas imagens (por exemplo, Trivy ou Docker Scout).

---

## 10. Compatibilidade com Kubernetes

O `nginx.conf` usa o host `backend` de propósito, para funcionar tanto no
Docker Compose quanto no Kubernetes:

```nginx
proxy_pass http://backend:8080/api/;
```

O projeto Kubernetes completo (3 nós k3s, MetalLB, MariaDB Galera, 3 réplicas
por componente e testes de failover) está em
[KUBERNETES_DEPLOY.md](KUBERNETES_DEPLOY.md). Resumo das diferenças em relação
ao Compose:

| Item | Docker Compose | Kubernetes |
|---|---|---|
| Banco | MySQL 8 | MariaDB 11.8 + Galera (3 réplicas) |
| Driver/URL | `jdbc:mysql` | `jdbc:mariadb` (ConfigMap `loja-config`) |
| Schema/seed | `init.sql` no primeiro boot + `data.sql` no backend | Job `db-init` único; backend com `SPRING_SQL_INIT_MODE=never` |
| Configuração | `.env` | Secret `loja-secret` + ConfigMap `loja-config` |
| Acesso | `localhost:8081` | VIP do MetalLB (Service `frontend` tipo `LoadBalancer`) |
| Probes | healthcheck do Compose | readiness `/actuator/health/readiness` (inclui DB) e liveness `/actuator/health/liveness` (sem DB) |

No Kubernetes não existe `depends_on`: o initContainer do backend espera a
tabela `lojadb.categoria` existir, o Job `db-init` roda depois do Galera
estar pronto e as probes controlam o tráfego. O MySQL Connector/J 8+ não é
compatível com MariaDB 11.x; por isso o backend inclui também o
MariaDB Connector/J e usa `jdbc:mariadb` no cluster.

O Compose continua sendo a forma mais simples de desenvolvimento local. Para
produção, troque as senhas, não exponha o banco e use TLS na frente do
frontend.


## 11. Solução de problemas

### Porta 8081 ou 3306 em uso

Altere no `.env`:

```properties
FRONTEND_PORT=8082
MYSQL_PORT=3307
```

Depois:

```bash
docker compose up -d
```

### Backend unhealthy

```bash
docker compose logs backend
```

Verifique:

- se `MYSQL_PASSWORD` no `.env` é igual à senha usada pelo MySQL;
- se `JWT_SECRET` tem pelo menos 32 bytes;
- se `ADMIN_PASSWORD` foi definido;
- se o MySQL está `healthy` em `docker compose ps`;
- se o volume foi criado com um schema antigo. Nesse caso, recrie:
  `docker compose down -v` e `docker compose up -d --build`.

### Frontend retorna 502 Bad Gateway

O Nginx não conseguiu falar com o backend. Verifique:

```bash
docker compose ps
docker compose logs backend
```

Se o backend foi recriado sozinho, o Nginx pode manter o IP antigo em cache.
Reinicie o frontend para resolver o DNS novamente:

```bash
docker compose restart frontend
```

### `Schema-validation: missing table` ou `wrong column type`

O volume do MySQL foi inicializado com uma versão antiga do `init.sql`.
Recrie o banco:

```bash
docker compose down -v
docker compose up -d --build
```

Isso apaga os dados existentes.

### O `init.sql` não foi executado

Ele só roda quando o volume `mysql_data` está vazio. Para forçar:

```bash
docker compose down -v
docker compose up -d --build
```

### Erro de variável obrigatória no Compose

Se aparecer uma mensagem como `Defina MYSQL_PASSWORD no arquivo .env`,
crie o `.env` a partir do `.env.example` e preencha os valores:

```bash
cp .env.example .env
```

### Container antigo do MySQL (`mysql-db`) ainda existe

Se você usava o compose anterior, que tinha `container_name: mysql-db`,
execute uma vez:

```bash
docker compose down --remove-orphans
```

Se o container antigo ainda estiver rodando e ocupando a porta 3306:

```bash
docker rm -f mysql-db
```

O volume nomeado com os dados não é removido por esse comando.

### Build do Maven ou do npm falha

- Confirme que a máquina tem acesso à internet para baixar dependências.
- Tente rebuild sem cache:

```bash
docker compose build --no-cache
docker compose up -d
```

- Se o `npm ci` reclamar do lockfile, sincronize o `package-lock.json` com o
  `package.json` no ambiente de desenvolvimento e faça o build novamente.

### Docker bloqueado nesta máquina

Este ambiente não permite executar Docker. Os arquivos estão prontos para uso
em outra máquina. Para validar a sintaxe em um host com Docker:

```bash
docker compose config
```

---

## 12. Limpeza

Remover containers, rede, volume e imagens construídas localmente:

```bash
docker compose down -v --rmi local --remove-orphans
```

Remover apenas containers e rede, mantendo os dados:

```bash
docker compose down --remove-orphans
```

Remover imagens órfãs (com cuidado):

```bash
docker image prune -f
```

Evite `docker system prune -a --volumes` sem revisar o que será apagado.

---

## 13. Checklist rápido

```bash
# 1. Configurar segredos
cp .env.example .env
# edite MYSQL_ROOT_PASSWORD, MYSQL_PASSWORD, JWT_SECRET e ADMIN_PASSWORD

# 2. Subir tudo (MySQL -> backend -> frontend)
docker compose up -d --build --remove-orphans

# 3. Conferir a saúde
docker compose ps

# 4. Abrir a loja
# http://localhost:8081

# 5. Testar a API pelo proxy
curl http://localhost:8081/api/produtos

# 6. Derrubar mantendo os dados
docker compose down

# 7. Resetar completamente (apaga os dados)
docker compose down -v --remove-orphans
docker compose up -d --build
```
