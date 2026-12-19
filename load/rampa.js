// Perfil RAMPA (Paso 4): de 10 a 3 x la carga media (150 pedidos/s) en 10 min, se mantiene 4 min y
// baja a 0 en 4 min (el ejemplo del enunciado). Muestra si el escalado acompana una subida gradual y
// si baja de forma ordenada. Modelo abierto (ramping-arrival-rate): k6 envia la tasa pedida aunque el
// sistema se ponga lento, como hacen los clientes reales.
import { crearPedido, tokenInicial, resumen, UMBRALES, TENDENCIAS, MEDIA } from './comun.js';
export const options = {
  scenarios: { rampa: { executor: 'ramping-arrival-rate', startRate: 10, timeUnit: '1s',
    preAllocatedVUs: 200, maxVUs: 600,
    stages: [ { target: 3 * MEDIA, duration: '10m' }, { target: 3 * MEDIA, duration: '4m' }, { target: 0, duration: '4m' } ] } },
  thresholds: UMBRALES, summaryTrendStats: TENDENCIAS,
};
export function setup() { return tokenInicial(); }
export default function (datos) { crearPedido('rampa', datos); }
export function handleSummary(data) { return resumen(data, 'rampa'); }
