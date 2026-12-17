#!/usr/bin/env node
/*
 * Gera k8s/05-db-sql-configmap.yaml a partir dos arquivos SQL reais.
 * Uso (na raiz do repositorio): node scripts/render-db-sql-configmap.js
 *
 * Assim o schema/seed do cluster nao fica duplicado manualmente.
 */
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
const sources = [
  ['init.sql', path.join(root, 'database', 'scripts', 'init.sql')],
  ['data.sql', path.join(root, 'back', 'demo', 'src', 'main', 'resources', 'data.sql')],
];

function block(text) {
  const normalized = text
    .replace(/\r\n/g, '\n')
    .replace(/\r/g, '\n')
    .replace(/\n*$/, '\n');

  return normalized
    .split('\n')
    .map((line) => (line.length > 0 ? `    ${line}` : ''))
    .join('\n');
}

let yaml = `# ============================================================
# ATENCAO: arquivo gerado por scripts/render-db-sql-configmap.js.
# Nao edite manualmente. Altere:
#   - database/scripts/init.sql
#   - back/demo/src/main/resources/data.sql
# e rode o script novamente.
#
# O Job db-init executa estes arquivos uma unica vez, de forma
# serializada, evitando que 3 replicas do backend concorram no
# mesmo INSERT no Galera.
# ============================================================
apiVersion: v1
kind: ConfigMap
metadata:
  name: db-sql
  namespace: loja
  labels:
    app.kubernetes.io/part-of: loja
data:
`;

for (const [key, file] of sources) {
  yaml += `  ${key}: |\n${block(fs.readFileSync(file, 'utf8'))}`;
}

fs.writeFileSync(path.join(root, 'k8s', '05-db-sql-configmap.yaml'), yaml);
console.log('Gerado k8s/05-db-sql-configmap.yaml');
