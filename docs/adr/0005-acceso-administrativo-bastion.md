# ADR-0005: Administrar los nodos mediante un bastión con llaves SSH

Estado: Aceptado
Fecha: 2026-11-29

## Contexto
En la revisión Well-Architected de la Tarea 1 se registraron credenciales compartidas (R-09) y acceso SSH abierto (R-11). Los nodos de aplicación de la Tarea 2 están en subredes privadas, sin IP pública y sin salida a Internet. El equipo de TI es de 6 personas y el laboratorio debe mantenerse con costo mínimo. El enunciado de la Tarea 2 exige que exista un único punto de acceso administrativo.

## Alternativas consideradas
1. SSH directo a cada nodo con IP pública - (+) es lo más simple; (-) expone el puerto 22 de cada nodo a Internet y cada IP pública tiene costo por hora.
2. AWS Systems Manager Session Manager - (+) no abre puertos de entrada y centraliza la auditoría; (-) los nodos necesitan salida hacia los servicios de SSM (NAT Gateway o VPC endpoints, ambos con costo por hora) y un rol IAM adicional.
3. Bastión en la subred pública, con SSH solo desde la IP del administrador, solo llaves ed25519, sin root y con ProxyJump hacia los nodos.

## Decisión
Adoptaremos la alternativa 3. El bastión es la única máquina con el puerto 22 expuesto, y solo para la IP del administrador (/32). Los nodos aceptan SSH únicamente desde el security group del bastión. En todas las máquinas, cloud-init desactiva la autenticación por contraseña y el acceso de root, y solo permite al usuario `deploy`.

## Consecuencias
(+) Un solo punto de entrada, fácil de auditar; los nodos no tienen IP pública.
(+) No requiere NAT Gateway ni VPC endpoints.
(-) El bastión es un punto único de falla del plano de administración (no del servicio al usuario).
(-) Si la IP pública del administrador cambia, hay que actualizar `admin_cidr` y aplicar de nuevo.
(-) La llave privada vive en el equipo del administrador y debe protegerse con frase de paso.

## Cumplimiento
- La única regla de entrada del security group del bastión es 22/TCP desde una dirección /32 (verificable con `aws ec2 describe-security-group-rules`).
- `sshd -T` en cada nodo muestra `passwordauthentication no` y `permitrootlogin no`.
- Los intentos de acceso con contraseña y como root son rechazados (evidencia en el informe de la Tarea 2).
- En el Proyecto Final se reevaluará Session Manager cuando la capa de aplicación tenga salida controlada a Internet.

## Relación con requisitos y riesgos
- Característica: seguridad y privacidad (Tabla 1 del documento de arquitectura).
- Riesgos de la revisión Well-Architected: R-09 (SEC 2, SEC 3) y R-11 (SEC 5, SEC 6).
