// Perfil SOSTENIDA (Paso 4): 2 x la carga media (100 pedidos/s) constante durante DURACION (20 min por
// defecto; el enunciado pide 20 min o mas). Muestra si el escalado se estabiliza o si oscila, y si
// aparecen fugas de memoria o colas que no se vacian.
import { crearPedido, tokenInicial, resumen, UMBRALES, TENDENCIAS, MEDIA } from './comun.js';
export const options = {
  scenarios: { sostenida: { executor: 'constant-arrival-rate', rate: 2 * MEDIA, timeUnit: '1s',
    duration: __ENV.DURACION || '20m', preAllocatedVUs: 200, maxVUs: 400 } },
  thresholds: UMBRALES, summaryTrendStats: TENDENCIAS,
};
export function setup() { return tokenInicial(); }
export default function (datos) { crearPedido('sostenida', datos); }
export function handleSummary(data) { return resumen(data, 'sostenida'); }
