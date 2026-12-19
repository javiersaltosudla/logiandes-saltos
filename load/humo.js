// Prueba de humo (Preparacion): 20 pedidos/s durante 15 s desde app-1. Comprueba que el token,
// el WAF y la API responden y que la IP del generador NO recibe 429 (exenta de la limitacion de tasa).
import { crearPedido, tokenInicial, resumen, UMBRALES, TENDENCIAS } from './comun.js';
export const options = {
  scenarios: { humo: { executor: 'constant-arrival-rate', rate: 20, timeUnit: '1s', duration: '15s', preAllocatedVUs: 20, maxVUs: 50 } },
  thresholds: UMBRALES, summaryTrendStats: TENDENCIAS,
};
export function setup() { return tokenInicial(); }
export default function (datos) { crearPedido('humo', datos); }
export function handleSummary(data) { return resumen(data, 'humo'); }
