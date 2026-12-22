# TechHard — Frontend Angular

Frontend do e-commerce de eletrônicos e hardware, feito com **Angular 20 (standalone components)**, **Angular Material** e **SCSS**. O tema escuro com primária laranja é definido uma única vez em `src/styles.scss`.

## Requisitos

- Node.js 20.19+, 22.12+ ou 24
- npm
- Backend Spring Boot disponível em `http://localhost:8080` (branch `backend_api`)

## Como rodar em desenvolvimento

```bash
cd frontend
npm install
npm start
```

O script `start` usa o `proxy.conf.json` configurado no `angular.json`, que redireciona todas as chamadas `/api` para `http://localhost:8080`. Também é possível rodar explicitamente:

```bash
npx ng serve --proxy-config proxy.conf.json
```

Acesse `http://localhost:4200`.

## Build de produção

```bash
npm run build
```

A saída fica em `dist/frontend/browser`.

## Funcionalidades

- Catálogo em grid responsivo (4 colunas no desktop, 2 no mobile), com busca, filtro por categoria e paginação vindos da API.
- Detalhe do produto com seletor de quantidade e estoque.
- Carrinho persistido em `localStorage`, com contador na toolbar.
- Login, cadastro e logout com JWT; token e usuário em `localStorage`.
- Guards funcionais: `authGuard` e `adminGuard`.
- Checkout autenticado via `POST /api/pedidos` (itens e baixa de estoque no backend).
- Área admin com tabela paginada, criação, edição e exclusão de produtos.
- Página "Meus pedidos" consumindo `GET /api/pedidos/meus`.
- Botão de teste de carga no admin: 50 chamadas paralelas a `GET /api/teste/cpu`.

## Estrutura

```text
frontend/
├── proxy.conf.json
├── src/
│   ├── environments/environment.ts   # apiUrl = '/api'
│   ├── styles.scss                   # tema Material escuro/laranja + estilos globais
│   └── app/
│       ├── app.component.*           # toolbar, busca, categorias
│       ├── app.config.ts             # HttpClient, interceptor, locale pt-BR
│       ├── app.routes.ts
│       ├── core/                     # interceptor, guards e utilitário de erro
│       ├── models/                   # Categoria, Produto, Page, ItemCarrinho, Pedido, Auth
│       ├── services/                 # Produto, Categoria, Pedido, Auth, Carrinho, Teste
│       └── pages/                    # catálogo, detalhe, carrinho, login, cadastro, admin, pedidos
```

## Observações do MVP

- O token JWT fica no `localStorage` do navegador (evolução natural: cookie HttpOnly).
- Todas as chamadas usam a URL relativa `/api`; em produção o Nginx do frontend deve fazer o proxy para o backend.
- Valores em BRL usam o locale `pt-BR` registrado no `app.config.ts`.
- O usuário ADMIN é criado pelo backend conforme a configuração dele.
- Não há testes unitários nem CI por escopo do trabalho.
