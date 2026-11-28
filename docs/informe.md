# Informe EP3: Observabilidad y entornos reales en DevOps

**Asignatura:** DOY0101 Ingeniería DevOps, DUOC UC
**Integrantes:** Rodrigo Baeza y _(completar)_
**Repositorio:** https://github.com/Electro-Kerubin/devops-ev1

## 1. Objetivo y alcance

Desplegar el microservicio de geolocalización de Sanosysalvos en un clúster Kubernetes en AWS, integrando monitoreo, métricas y seguridad en el pipeline CI/CD, de modo que las decisiones técnicas se apoyen en datos y una falla crítica nunca llegue a producción.

El alcance es un microservicio (`geolocation-service`), su base de datos PostgreSQL y la puerta de entrada del clúster.

## 2. Monitoreo y observabilidad

| | Monitoreo | Observabilidad |
|---|---|---|
| Pregunta | ¿Está funcionando? | ¿Por qué no está funcionando? |
| En este proyecto | Alarmas de disponibilidad, CPU, reinicios y errores | Logs JSON, métricas por ruta y código, grafo de servicios y trazas |

## 3. Integración en el pipeline

| Herramienta | Dónde se integra | Qué permite decidir |
|---|---|---|
| JaCoCo | Job `test`; la cobertura se publica en CloudWatch | Si el cambio puede avanzar y si la calidad está bajando entre versiones |
| SonarCloud | Job `sonar-analysis` en Pull Requests | Si el código nuevo se puede fusionar |
| Snyk y Snyk Container | Jobs `snyk-scan` y `scan-image` | Actualizar una dependencia o documentar una excepción con vencimiento |
| gitleaks | Job `secret-scan` | Rechazar el cambio y rotar la credencial expuesta |
| Auditoría propia | Job `policy-audit` | Corregir configuraciones inseguras antes de construir la imagen |
| Istio | `observability/install.sh`, ejecutado por `deploy-eks` | Cifrado entre servicios, tráfico, latencia y errores sin cambiar código |
| Prometheus | Recolecta métricas; lo consulta `verify-release.sh` | Aceptar el despliegue o hacer rollback |
| Grafana y Kiali | Addons instalados por el pipeline | Localizar qué componente falla o está lento |
| Jaeger | Recibe trazas de los sidecars | Saber en qué tramo de una solicitud está la latencia |
| CloudWatch Logs y alarmas | `setup-cloudwatch.sh` | Cuándo intervenir y con qué evidencia buscar la causa |
| Dashboard CloudWatch | `setup-cloudwatch.sh` y `publish-metrics.sh` | Priorizar mejoras con la tendencia de entrega, calidad, recursos y errores |

## 4. Métricas, umbrales y acciones

| Métrica | Umbral | Quién actúa | Acción |
|---|---|---|---|
| Cobertura de líneas | < 80 % | Pipeline | Bloquea; escribir pruebas |
| Vulnerabilidades en dependencias | ≥ high | Pipeline | Bloquea; actualizar la versión |
| Vulnerabilidades en la imagen | critical | Pipeline | No publica la imagen |
| Respuestas 5xx tras desplegar | > 5 % | Pipeline | Rollback automático |
| Réplicas disponibles | < 2 | Alarma → equipo | Revisar eventos del pod y *readiness* (dependencias) |
| Reinicios de la aplicación | ≥ 3 | Alarma → equipo | Revisar logs previos al reinicio y límites de memoria |
| CPU de la aplicación | ≥ 80 % del límite | HPA y equipo | El HPA agrega réplicas; si persiste, ajustar requests y límites |
| CPU de nodos | ≥ 80 % | Equipo | Agregar un nodo o revisar el consumo |
| Logs `ERROR` | ≥ 5 en 5 min | Alarma → equipo | Buscar la causa en Logs Insights y las trazas |
| Duración del despliegue y lead time | Tendencia al alza | Equipo | Revisar cachés, arranque de la app y pasos lentos |
| Despliegues fallidos | Cualquiera | Equipo | Issue automático; analizar antes del siguiente cambio |

## 5. Decisiones técnicas tomadas en la EP3

| Observación | Decisión | Efecto |
|---|---|---|
| El registro de SQL (`show-sql`) imprimía consultas en varias líneas | Desactivarlo y usar logs JSON en Kubernetes | Cada evento es una línea filtrable por nivel |
| La única sonda `/actuator/health` incluía la base de datos: una caída de PostgreSQL reiniciaba la aplicación | Separar *liveness* y *readiness* (con base de datos) | Verificado en local: con la base detenida, *liveness* responde 200 y *readiness* 503 |
| El tiempo de espera de conexión por defecto superaba el del gateway | Reducirlo a 10 s | La aplicación informa el error antes de que el cliente agote su espera |
| Los controladores de errores no dejaban registro | Registrar `WARN` sin datos sensibles | Los errores de cliente se pueden contar y analizar |
| El namespace `restricted` es incompatible con el init privilegiado de Istio | Instalar Istio CNI | Se mantiene la política de seguridad |
| Con sidecar, el contenedor que esperaba a PostgreSQL dejaba de ser fiable | Eliminarlo y apoyarse en sondas | Arranque más simple |
| Había una clave JWT y una contraseña versionadas en `k8s/` | Crear el Secret desde GitHub Secrets y agregar gitleaks | El repositorio ya no entrega credenciales de despliegue |
| El material de clase usa `istioctl` 1.26.2 con addons 1.20 | Una sola versión (1.31.4) compatible con EKS 1.35 | Sin desfases entre componentes |
| El material publica Kiali con un LoadBalancer | Acceder con `istioctl dashboard` | Las consolas no quedan en internet |
| El material usa `us-east-1`, donde la política (SCP) de la organización deniega EKS | Desplegar en `us-east-2` en vez de relajar la política | Se mantiene el control de la organización |

**Caso real de bloqueo (28-11-2026, PR #34):** Snyk detuvo el pipeline por 14 vulnerabilidades (7 críticas y 7 altas) en el driver de PostgreSQL y en componentes de Spring. Las etapas siguientes se omitieron y el merge quedó bloqueado ([captura](evidencias/ie6-falla-dependencia.png)). En vez de ignorar los avisos se actualizó Spring Boot de 4.1.2 a 4.1.3 y el driver de 42.7.14 a 42.7.15, y se repitieron las pruebas.

**Revisión por pares:** el ruleset no exige aprobación de otra persona porque no hay un segundo revisor disponible, y el autor no puede aprobar su propio Pull Request. El control de entrada recae en el Pull Request obligatorio y en los 7 checks automáticos. Con un segundo integrante, se volvería a exigir al menos una aprobación.

_(Agregar aquí las decisiones que surjan al operar el clúster, con la métrica o log que las motivó.)_

## 6. Mejora continua

El ciclo es: **medir** (pipeline y clúster), **detectar** (dashboard y alarmas), **diagnosticar** (logs, Kiali, trazas), **corregir** (Pull Request que vuelve a pasar por todos los controles) y **comprobar** (la tendencia en el dashboard).

Mejoras siguientes:
- Definir objetivos de nivel de servicio (disponibilidad y latencia) y alertar sobre su presupuesto de error.
- Despliegue canario con Istio antes de enviar el 100 % del tráfico.
- Persistir las métricas de Prometheus y reducir el muestreo de trazas.
- Base de datos administrada (Amazon RDS) y gestor de secretos externo.

## 7. Evidencias

Las capturas están en [`evidencias/`](evidencias/README.md).

| IE | Evidencia |
|---|---|
| IE1 Monitoreo y logs | _pendiente_ |
| IE2 Despliegue orquestado | _pendiente_ |
| IE3 Dashboards | _pendiente_ |
| IE5 Cumplimiento | _pendiente_ |
| IE6 Detención ante fallas | _pendiente_ |

## 8. Declaración de uso de inteligencia artificial

Se utilizó **Claude** (Anthropic), mediante Claude Code, como apoyo en:

- el análisis de la rúbrica y del material, y el plan de trabajo;
- la redacción del pipeline, los scripts, los manifiestos de Kubernetes, la configuración de observabilidad y las pruebas;
- la redacción y estructura del README y de este informe.

El equipo es responsable de revisar, ejecutar y validar lo entregado. Las reflexiones individuales son de autoría de cada integrante.

**Cita:** Anthropic. (2026). *Claude* (modelo Claude Sonnet 5.5) [Modelo de lenguaje de gran tamaño]. https://claude.ai

## 9. Conclusiones

_(Conclusión conjunta del equipo.)_

### Reflexión individual: Rodrigo Baeza

_(Escribir con tus palabras. Preguntas guía: ¿qué problema te mostró la observabilidad que no habrías visto antes?, ¿qué decisión tomaste a partir de un dato?, ¿qué te costó más y cómo lo resolviste?, ¿qué harías distinto?)_

### Reflexión individual: _(nombre de la pareja)_

_(Escribir con tus palabras, con las mismas preguntas guía.)_
