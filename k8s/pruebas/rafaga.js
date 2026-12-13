// Prueba de rafaga (HTTP flood) del Paso 4: 200 solicitudes/s durante 30 s desde UNA IP (el tunel).
// Con la limitacion de 10 solicitudes/s y rafaga de 20 por IP, se espera que pasen unas
// 10 x 30 + 20 = 320 solicitudes (200) y el resto reciba 429, sin que el servicio se degrade.
// Uso: SSL_CERT_FILE=data/tls/ca.crt k6 run -e TOKEN=... -e PEDIDO=... k8s/pruebas/rafaga.js
import http from 'k6/http';
import { Counter, Trend } from 'k6/metrics';

const API = __ENV.API || 'https://api.logiandes.local:8443/api';
const c200 = new Counter('respuestas_200');
const c429 = new Counter('respuestas_429');
const cotros = new Counter('respuestas_otras');
const t200 = new Trend('latencia_200', true);
const t429 = new Trend('latencia_429', true);

export const options = {
  scenarios: {
    rafaga: {
      executor: 'constant-arrival-rate',
      rate: 200,
      timeUnit: '1s',
      duration: '30s',
      preAllocatedVUs: 100,
      maxVUs: 400,
    },
  },
  summaryTrendStats: ['avg', 'med', 'p(95)', 'max'],
};

export default function () {
  const r = http.get(`${API}/pedidos/${__ENV.PEDIDO}`, {
    headers: { Authorization: `Bearer ${__ENV.TOKEN}`, 'X-Prueba': 'P3-rafaga' },
    timeout: '10s',
  });
  if (r.status === 200) { c200.add(1); t200.add(r.timings.duration); }
  else if (r.status === 429) { c429.add(1); t429.add(r.timings.duration); }
  else { cotros.add(1, { status: String(r.status) }); }
}

export function handleSummary(data) {
  const m = data.metrics;
  const v = (k, f) => (m[k] && m[k].values[f] !== undefined ? m[k].values[f] : 0);
  const resumen = {
    solicitudes: v('http_reqs', 'count'),
    tasa_lograda_rps: Number(v('http_reqs', 'rate').toFixed(1)),
    respuestas_200: v('respuestas_200', 'count'),
    respuestas_429: v('respuestas_429', 'count'),
    respuestas_otras: v('respuestas_otras', 'count'),
    latencia_200_p95_ms: Number(v('latencia_200', 'p(95)').toFixed(1)),
    latencia_429_p95_ms: Number(v('latencia_429', 'p(95)').toFixed(1)),
    latencia_total_p95_ms: Number(v('http_req_duration', 'p(95)').toFixed(1)),
  };
  const texto = Object.entries(resumen).map(([k, x]) => `${k.padEnd(24)} ${x}`).join('\n') + '\n';
  return { stdout: texto, 'k8s/evidencias/05-rafaga-resumen.json': JSON.stringify(resumen, null, 2) };
}
