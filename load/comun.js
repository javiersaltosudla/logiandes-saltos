// Funciones comunes de las pruebas de carga de la Tarea 7 (k6 v2). Se ejecutan en app-1.
// - Token: credenciales de cliente de integracion-farmasur (rol cliente-corporativo). setup() pide UN
//   token que todos los VU usan al empezar (como una integracion real, que no pide un token por
//   solicitud). Cada VU lo renueva por su cuenta antes de que venza (dura 120 s), con un margen al azar
//   de 20 a 60 s para que las renovaciones no lleguen todas juntas. Si Keycloak no responde, el VU
//   espera de 5 a 10 s antes de volver a pedirlo (sin esto, cada iteracion repetia la peticion y la
//   prueba generaba una avalancha de solicitudes de token que no forma parte del perfil de carga).
//   El secreto llega por la variable de entorno KC_SECRET (nunca en el codigo ni en la linea de comandos).
// - Pedido: la misma mezcla de la Tarea 5 (85 % confirmados, 10 % sin cobertura -> compensacion,
//   5 % clientes sin cupo -> cancelados), para que la SAGA genere eventos en todas las colas.
// - Todo pasa por el borde de la Tarea 6 (TLS, WAF, JWT). La IP de app-1 esta exenta SOLO de la
//   limitacion de tasa por IP (k8s/borde/generador-carga.vars).
import http from 'k6/http';
import { check } from 'k6';
import { Counter } from 'k6/metrics';

export const API = __ENV.API || 'https://api.logiandes.local:30443/api';
export const AUTH = __ENV.AUTH || 'https://auth.logiandes.local:30443/realms/logiandes/protocol/openid-connect/token';
export const MEDIA = Number(__ENV.TASA_MEDIA || 50);   // carga media de referencia: pedidos por segundo
const DESTINOS = ['Quito', 'Guayaquil', 'Cuenca', 'Loja', 'Manta', 'Ambato'];

const c201 = new Counter('respuestas_201');
const c4xx = new Counter('respuestas_4xx');
const c5xx = new Counter('respuestas_5xx');
const csin = new Counter('sin_respuesta');
const ctok = new Counter('errores_token');
const csintok = new Counter('pedidos_sin_token');

let token = null;
let vence = 0;
let margen = 20 + Math.random() * 40;
let esperarHasta = 0;

// Lo llama setup() de cada perfil: un token inicial compartido por todos los VU.
export function tokenInicial() {
  const r = http.post(AUTH, { grant_type: 'client_credentials', client_id: 'integracion-farmasur',
    client_secret: __ENV.KC_SECRET }, { tags: { name: 'token' }, timeout: '10s' });
  if (r.status !== 200) throw new Error(`No se pudo obtener el token inicial: HTTP ${r.status}`);
  const j = r.json();
  return { token: j.access_token, vence: Date.now() / 1000 + j.expires_in };
}

function obtenerToken(datos) {
  const ahora = Date.now() / 1000;
  if (!token && datos && datos.token && ahora < datos.vence - margen) {
    token = datos.token;
    vence = datos.vence;
  }
  if (token && ahora < vence - margen) return token;
  if (ahora < esperarHasta) return ahora < vence ? token : null;   // en espera tras una falla
  const r = http.post(AUTH, { grant_type: 'client_credentials', client_id: 'integracion-farmasur',
    client_secret: __ENV.KC_SECRET }, { tags: { name: 'token' }, timeout: '10s' });
  if (r.status === 200) {
    const j = r.json();
    token = j.access_token;
    vence = ahora + j.expires_in;
    margen = 20 + Math.random() * 40;
  } else {
    ctok.add(1);
    esperarHasta = ahora + 5 + Math.random() * 5;
    if (ahora >= vence) token = null;
  }
  return token;
}

function entero(min, max) { return Math.floor(Math.random() * (max - min + 1)) + min; }

function pedido() {
  const r = Math.random();
  const cliente = r >= 0.10 && r < 0.15 ? `CLI-RIESGO-0${entero(1, 5)}` : `CLI-${String(entero(1, 500)).padStart(4, '0')}`;
  const destino = r < 0.10 ? 'Galapagos' : DESTINOS[entero(0, DESTINOS.length - 1)];
  return { cliente, destino, total: Math.round(Math.random() * 49000 + 1000) / 100 };
}

export function crearPedido(perfil, datos) {
  const t = obtenerToken(datos);
  if (!t) { csintok.add(1); return; }   // pedido que no se pudo enviar: cuenta como falla
  const r = http.post(`${API}/pedidos`, JSON.stringify(pedido()), {
    headers: { Authorization: `Bearer ${t}`, 'Content-Type': 'application/json', 'X-Prueba': `T7-${perfil}` },
    tags: { name: 'POST /api/pedidos' }, timeout: '15s',
  });
  if (r.status === 201) c201.add(1);
  else if (r.status === 0) csin.add(1);
  else if (r.status >= 500) c5xx.add(1, { status: String(r.status) });
  else c4xx.add(1, { status: String(r.status) });
  check(r, { 'pedido creado (201)': (x) => x.status === 201 });
}

// Umbrales = SLO de la API de pedidos (Tarea 1): p95 < 400 ms y menos de 0,1 % de error.
// No detienen la prueba (abortOnFail falso): se mide hasta el final, se cumpla o no.
export const UMBRALES = {
  'http_req_duration{name:POST /api/pedidos}': [{ threshold: 'p(95)<400', abortOnFail: false }],
  'http_req_failed{name:POST /api/pedidos}': [{ threshold: 'rate<0.001', abortOnFail: false }],
};

export function resumen(data, perfil) {
  const m = data.metrics;
  const v = (k, f) => (m[k] && m[k].values[f] !== undefined ? m[k].values[f] : 0);
  const k = 'http_req_duration{name:POST /api/pedidos}';
  const f = 'http_req_failed{name:POST /api/pedidos}';
  const total = v('respuestas_201', 'count') + v('respuestas_4xx', 'count') + v('respuestas_5xx', 'count') + v('sin_respuesta', 'count');
  const sinToken = v('pedidos_sin_token', 'count');
  const intentos = total + sinToken;
  const fallaTotal = intentos > 0 ? (intentos - v('respuestas_201', 'count')) / intentos : 0;
  const r = {
    perfil, etiqueta: __ENV.ETIQUETA || '', id: __ENV.ID || '', tasa_media: MEDIA,
    pedidos_enviados: total,
    tasa_lograda_rps: Number((total / ((data.state.testRunDurationMs || 1) / 1000)).toFixed(1)),
    respuestas_201: v('respuestas_201', 'count'),
    respuestas_4xx: v('respuestas_4xx', 'count'),
    respuestas_5xx: v('respuestas_5xx', 'count'),
    sin_respuesta: v('sin_respuesta', 'count'),
    errores_token: v('errores_token', 'count'),
    pedidos_sin_token: sinToken,
    // Tasa de error del perfil: pedidos intentados que NO terminaron en 201 (incluye los que no se
    // enviaron por falta de token). La de HTTP sola queda en tasa_error_http_pct.
    tasa_error_pct: Number((100 * fallaTotal).toFixed(3)),
    tasa_error_http_pct: Number((100 * v(f, 'rate')).toFixed(3)),
    p50_ms: Number(v(k, 'med').toFixed(1)),
    p95_ms: Number(v(k, 'p(95)').toFixed(1)),
    p99_ms: Number(v(k, 'p(99)').toFixed(1)),
    max_ms: Number(v(k, 'max').toFixed(1)),
    iteraciones_descartadas: v('dropped_iterations', 'count'),
    vus_max: v('vus_max', 'max'),
    duracion_s: Math.round((data.state.testRunDurationMs || 0) / 1000),
    cumple_p95: v(k, 'p(95)') < 400,
    cumple_error: fallaTotal < 0.001,
  };
  const texto = Object.entries(r).map(([x, y]) => `${x.padEnd(24)} ${y}`).join('\n') + '\n';
  const archivo = `resultados/${__ENV.ID || perfil}.json`;
  return { stdout: texto, [archivo]: JSON.stringify(r, null, 2) };
}

export const TENDENCIAS = ['avg', 'med', 'p(95)', 'p(99)', 'max'];
