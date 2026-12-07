# ADR-0007: Residencia de los datos y custodia de las claves del almacenamiento de objetos

Estado: Aceptado
Fecha: 2026-12-07

> Nota de numeración: el enunciado de la Tarea 4 sugiere el nombre `0005-residencia-de-datos.md`, pero el número 0005 ya está asignado al acceso administrativo por bastión (Tarea 2) y el 0006 al modo de replicación (Tarea 3). Para conservar la secuencia del registro, esta decisión se registra como ADR-0007.

## Contexto
LogiAndes opera desde Quito (40 000 envíos al día, 650 conductores) y su carga productiva está en AWS us-east-1 con DR en us-east-2 (ADR-0003). En la Tarea 4 se incorpora un almacenamiento de objetos S3 compatible para tres conjuntos de datos: documentos de envío, evidencias de entrega y respaldos de PostgreSQL. Varios contienen datos personales de clientes y destinatarios, por lo que su ubicación fuera del Ecuador es una **transferencia internacional** según la Ley Orgánica de Protección de Datos Personales (LOPDP, arts. 55 a 61). La Norma General de Transferencias de la Superintendencia de Protección de Datos Personales (Resolución SPDP-SPD-2026-0004-R) admite la transferencia hacia países con nivel adecuado, con garantías adecuadas (cláusulas contractuales tipo, normas corporativas vinculantes, códigos o certificaciones) o con autorización excepcional, y exige conservar la documentación de respaldo al menos tres años. El riesgo R-10 de la Tarea 1 («datos personales sin clasificar, cifrado no verificado y transferencia internacional sin evaluar») sigue abierto, y ADR-0003 dejó como condición un contrato de encargo y «cifrado con claves propias».

Objetivos del almacenamiento de objetos (Tarea 1): RPO ≤ 1 h (copia en la región de DR en ≤ 1 h), RTO ≤ 8 h y disponibilidad de 99,9 %.

### Inventario de datos
| Dato | Bucket | Clave KMS | Contiene datos personales | Retención | Ubicación propuesta |
|---|---|---|---|---|---|
| Guías de remisión y facturas electrónicas (XML y RIDE) | `documentos` (versionado) | `clave-documentos-2` (antes `clave-documentos`) | Sí: nombres, RUC o cédula, direcciones | 7 años (comprobantes electrónicos, SRI) | us-east-1 con copia en us-east-2; KEK en el OpenBao de LogiAndes (Quito) |
| Fotos y firmas de entrega (POD) | `evidencias` | `clave-evidencias` | Sí: imagen y firma del receptor | 1 año (supuesto: plazo de reclamos y auditorías del cliente, a validar con el negocio) | us-east-1 con copia en us-east-2; KEK en Quito |
| Respaldos de PostgreSQL (completos, diferenciales y WAL) | `pg-backups` (versionado) | `clave-respaldos` + cifrado propio de pgBackRest | Sí: clientes y destinatarios de los pedidos | 2 respaldos completos + WAL; versiones no actuales 7 días | us-east-1 (repo2) y Amazon S3 (repo1); copia en us-east-2 |
| Claves raíz por dominio y fragmentos de desellado | (OpenBao, no es un bucket) | Barrera de OpenBao, Shamir 3/2 | No (pero dan acceso a todo lo anterior) | Mientras exista un objeto cifrado con ellas | Ecuador (Quito), bajo custodia de LogiAndes |

Volumen estimado (supuesto, a validar con el negocio): 40 000 guías y facturas/día × 100 KB ≈ 4 GB/día (≈ 1,46 TB/año) y 40 000 fotos y firmas/día × 300 KB ≈ 12 GB/día (≈ 4,38 TB/año); WAL medido en la Tarea 3: ≤ 911 MB/h.

## Alternativas consideradas
1. **Todo en AWS (us-east-1 con copia en us-east-2) y claves en AWS KMS** - (+) menor latencia para los servicios desplegados en us-east-1, menor esfuerzo operativo y copia fuera del sitio nativa; (-) los datos personales y las claves quedan bajo custodia del proveedor en EE. UU.: la transferencia depende por completo de garantías contractuales y LogiAndes no puede impedir técnicamente el descifrado por parte del proveedor.
2. **Todo en Ecuador (centro de datos propio en Quito, junto al WMS)** - (+) no hay transferencia internacional y la custodia es total; (-) cada operación de la aplicación en us-east-1 viaja a Quito (≈ 122 ms de ida y vuelta medidos en ADR-0003), se necesita un segundo sitio en el país para cumplir el RPO de 1 h fuera del sitio, y la inversión inicial y la operación 24×7 recaen en un equipo de TI de 6 personas.
3. **Mixto: objetos en AWS us-east-1 con copia en us-east-2, claves bajo custodia de LogiAndes en Quito** - (+) los objetos están junto a la aplicación (latencia baja), la copia en us-east-2 cumple el RPO de 1 h, y las claves raíz nunca salen de Ecuador: sin el OpenBao de LogiAndes los objetos en AWS son ilegibles («hold your own key»); (-) la transferencia sigue existiendo y requiere garantías adecuadas; si el enlace Quito-AWS cae, KES solo sigue cifrando y descifrando con las claves que tenga en caché, y la operación de OpenBao (desellado, custodios) queda a cargo de LogiAndes.

## Decisión
Adoptaremos la alternativa 3. Los buckets `documentos`, `evidencias` y `pg-backups` residirán en us-east-1 con copia asíncrona a us-east-2 (replicación entre sitios del almacenamiento y repo1 de pgBackRest en S3). Las claves raíz por dominio residirán en un OpenBao (fork de HashiCorp Vault) de LogiAndes en Quito, con desellado por dos de tres custodios; KES se ejecutará en AWS junto al almacenamiento y solo guardará claves en memoria (caché). La transferencia internacional se ampara en garantías adecuadas (contrato de encargo con el proveedor y cláusulas contractuales tipo) y su documentación se conservará al menos tres años.

En el laboratorio de la Tarea 4, OpenBao y KES corren en la misma VM que el almacenamiento (us-east-1b) por costo; la separación física de las claves es la meta de producción.

## Consecuencias
(+) El cifrado con claves propias convierte la custodia de las claves en un control técnico, no solo contractual.
(+) La rotación y el retiro de claves se hacen por dominio, sin tocar los otros conjuntos.
(-) Depender de un OpenBao en Quito agrega un punto de falla: se configurará la caché de KES en modo sin conexión (30 minutos, supuesto) y un procedimiento de desellado probado.
(-) Hay que mantener el registro de la transferencia (base legal, destinatarios, garantías) y revisarlo cuando cambie el proveedor o la región.
(-) Costo: al cumplir el primer año (5 840 GB útiles), el almacenamiento propio en EBS gp3 cuesta ≈ US$1 869/mes en las dos regiones (EC:2 duplica la capacidad bruta; US$0,08 por GB-mes) y la copia a us-east-2 ≈ US$5/mes (480 GB a US$0,01 por GB), unos US$1 874/mes (≈ 23 % del presupuesto de US$8 000). Como referencia, S3 Standard costaría ≈ US$274/mes (US$0,023 por GB-mes). Con 7 años de documentos el almacenamiento propio llega a ≈ US$4 672/mes: se planificará mover los objetos de más de un año a un nivel de menor costo. Supuestos de volumen a validar con el negocio; precios de lista de us-east-1, diciembre de 2026.

## Cumplimiento
- `mc encrypt info` de cada bucket muestra SSE-KMS con la clave de su dominio y `mc stat` muestra la clave de cada objeto.
- El registro de auditoría de OpenBao (`/openbao/logs/audit.log`) muestra cada uso de las claves por parte de KES.
- Prueba trimestral: sellar OpenBao y comprobar que los objetos no se pueden leer; desellar y comprobar que vuelven a ser legibles (`storage/scripts/prueba-desellado.sh`).
- Registro de la transferencia internacional actualizado y revisado una vez al año.

## Relación con requisitos y riesgos
- Tarea 1: objetivos del almacenamiento de objetos (RPO ≤ 1 h, RTO ≤ 8 h, 99,9 %); R-10 (datos personales y transferencia internacional) y R-09 (credenciales compartidas, mitigado con una cuenta por servicio).
- ADR-0003: región primaria us-east-1 y DR en us-east-2; condición de cifrado con claves propias.
- ADR-0008: producto de almacenamiento de objetos (fork de MinIO).
