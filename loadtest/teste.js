import http from 'k6/http';
import { check, sleep } from 'k6';

// A URL base vem SEMPRE da variavel de ambiente BASE_URL.
// No cluster k3s, use o VIP do Service frontend. Exemplo:
//   BASE_URL=http://192.168.1.240 k6 run loadtest/teste.js
const BASE_URL = (__ENV.BASE_URL || '').replace(/\/+$/, '');

if (!BASE_URL) {
  throw new Error(
    'Defina BASE_URL. Exemplo: BASE_URL=http://localhost:8081 k6 run loadtest/teste.js'
  );
}

const CATEGORIAS = [1, 2, 3, 4, 5];

export const options = {
  // Evita manter os corpos das respostas na memoria durante o teste.
  discardResponseBodies: true,

  stages: [
    { duration: '30s', target: 50 },  // rampa: 0 -> 50 VUs
    { duration: '1m', target: 200 },  // rampa: 50 -> 200 VUs
    { duration: '30s', target: 0 },   // rampa: 200 -> 0 VUs
  ],

  thresholds: {
    http_req_failed: ['rate<0.05'],  // menos de 5% de requisicoes com falha
    http_req_duration: ['p(95)<2000'], // 95% abaixo de 2000 ms
  },
};

export default function () {
  const categoria = CATEGORIAS[Math.floor(Math.random() * CATEGORIAS.length)];

  const cenarios = [
    {
      nome: 'categoria',
      caminho: `/api/produtos?categoria=${categoria}&page=0&size=12`,
    },
    {
      nome: 'busca',
      caminho: '/api/produtos?busca=rtx',
    },
    {
      nome: 'cpu',
      caminho: '/api/teste/cpu',
    },
  ];

  // Rodizio: cada iteracao do usuario virtual usa um endpoint diferente.
  const cenario = cenarios[__ITER % cenarios.length];
  const url = `${BASE_URL}${cenario.caminho}`;

  const resposta = http.get(url, {
    tags: { endpoint: cenario.nome },
  });

  check(resposta, {
    'status HTTP 200': (r) => r.status === 200,
  });

  sleep(1);
}
