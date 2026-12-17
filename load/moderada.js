// Carga moderada (Paso 1): la carga media de referencia (TASA_MEDIA, 50 pedidos/s) durante 12 min.
// Sirve para MEDIR el consumo real de cada contenedor y dimensionar requests y limits
// (scaling/dimensionar.py usa los ultimos 10 min: los 2 primeros son de calentamiento).
import { crearPedido, resumen, UMBRALES, TENDENCIAS, MEDIA } from './comun.js';
export const options = {
  scenarios: { moderada: { executor: 'constant-arrival-rate', rate: MEDIA, timeUnit: '1s', duration: '12m',
    preAllocatedVUs: 50, maxVUs: 200 } },
  thresholds: UMBRALES, summaryTrendStats: TENDENCIAS,
};
export default function () { crearPedido('moderada'); }
export function handleSummary(data) { return resumen(data, 'moderada'); }
