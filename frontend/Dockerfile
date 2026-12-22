# ============================================================
# Estagio 1: build do Angular 20
# ============================================================
FROM node:24.24.0-alpine AS build

WORKDIR /app

# Copia apenas os manifests para aproveitar o cache do npm
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

COPY . .
RUN npm run build -- --configuration production

# ============================================================
# Estagio 2: runtime minimo com Nginx (somente arquivos estaticos)
# ============================================================
FROM nginx:1.30.9-alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf

# angular.json: projeto "frontend" -> dist/frontend/browser (Angular 20)
COPY --from=build /app/dist/frontend/browser /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=5 \
  CMD wget -q -O /dev/null http://127.0.0.1/healthz || exit 1
