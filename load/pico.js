// Perfil PICO (Paso 4): 3 min a la carga media (50/s), salto en 10 s a 5 x la carga media (250/s),
// 2 min 30 s arriba, vuelta a 50/s y 6 min para observar la recuperacion y la bajada de replicas.
// Representa a un cliente corporativo que carga cientos de pedidos de golpe o un pico tipo Black
// Friday (x5, Sesion 12). Mide la velocidad de reaccion del escalado.
import { crearPedido, tokenInicial, resumen, UMBRALES, TENDENCIAS, MEDIA } from './comun.js';
export const options = {
  scenarios: { pico: { executor: 'ramping-arrival-rate', startRate: MEDIA, timeUnit: '1s',
    preAllocatedVUs: 200, maxVUs: 600,
    stages: [ { target: MEDIA, duration: '3m' }, { target: 5 * MEDIA, duration: '10s' }, { target: 5 * MEDIA, duration: '2m30s' },
      { target: MEDIA, duration: '10s' }, { target: MEDIA, duration: '6m' } ] } },
  thresholds: UMBRALES, summaryTrendStats: TENDENCIAS,
};
export function setup() { return tokenInicial(); }
export default function (datos) { crearPedido('pico', datos); }
export function handleSummary(data) { return resumen(data, 'pico'); }
