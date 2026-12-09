# Sanosysalvos - Geolocation Service

Microservicio de geolocalización de la plataforma Sanosysalvos (Spring Boot 4.1, Java 21, PostgreSQL, JWT).
El repositorio incluye el **pipeline CI/CD en GitHub Actions**, el despliegue en **Kubernetes sobre AWS (EKS)** con **observabilidad automatizada** y las **políticas de cumplimiento** que detienen el pipeline ante fallas críticas.

Evaluación Parcial 3 de DOY0101 - Ingeniería DevOps (DuocUC). Este documento reúne el [informe](#parte-1-informe-ep3) y la [documentación técnica](#parte-2-documentación-técnica).

> El repositorio de la imagen y algunas carpetas usan el nombre `sanosysalvos-imagenes-service`; el servicio que contiene es `geolocation-service`.

## Contenido

**[Parte 1. Informe EP3](#parte-1-informe-ep3)**

- [1.1 Objetivo y alcance](#11-objetivo-y-alcance)
- [1.2 Monitoreo y observabilidad](#12-monitoreo-y-observabilidad)
- [1.3 Integración en el pipeline](#13-integración-en-el-pipeline)
- [1.4 Métricas, umbrales y acciones](#14-métricas-umbrales-y-acciones)
- [1.5 Decisiones técnicas tomadas en la EP3](#15-decisiones-técnicas-tomadas-en-la-ep3)
- [1.6 Mejora continua](#16-mejora-continua)
- [1.7 Evidencias](#17-evidencias)
- [1.8 Declaración de uso de inteligencia artificial](#18-declaración-de-uso-de-inteligencia-artificial)
- [1.9 Conclusiones](#19-conclusiones)

**[Parte 2. Documentación técnica](#parte-2-documentación-técnica)**

- [2.1 Mapa de la rúbrica](#21-mapa-de-la-rúbrica)
- [2.2 Arquitectura](#22-arquitectura)
- [2.3 Ejecución local](#23-ejecución-local)
- [2.4 Pipeline CI/CD](#24-pipeline-cicd)
- [2.5 Observabilidad](#25-observabilidad)
- [2.6 Cumplimiento y bloqueos](#26-cumplimiento-y-bloqueos)
- [2.7 Despliegue en AWS paso a paso](#27-despliegue-en-aws-paso-a-paso)
- [2.8 Contenedores y orquestación](#28-contenedores-y-orquestación)
- [2.9 Trazabilidad](#29-trazabilidad)
- [2.10 Estrategia de ramas](#210-estrategia-de-ramas)
- [2.11 Equipo y uso de IA](#211-equipo-y-uso-de-ia)
- [2.12 Mapa de la rúbrica del examen (EFT)](#212-mapa-de-la-rúbrica-del-examen-eft)

---

# Parte 1. Informe EP3

**Asignatura:** DOY0101 Ingeniería DevOps, DUOC UC
**Integrante:** Rodrigo Baeza
**Repositorio:** https://github.com/Electro-Kerubin/devops-ev1

## 1.1 Objetivo y alcance

Desplegar el microservicio de geolocalización de Sanosysalvos en un clúster Kubernetes en AWS, integrando monitoreo, métricas y seguridad en el pipeline CI/CD, de modo que las decisiones técnicas se apoyen en datos y una falla crítica nunca llegue a producción.

El alcance es un microservicio (`geolocation-service`), su base de datos PostgreSQL y la puerta de entrada del clúster.

## 1.2 Monitoreo y observabilidad

| | Monitoreo | Observabilidad |
|---|---|---|
| Pregunta | ¿Está funcionando? | ¿Por qué no está funcionando? |
| En este proyecto | Alarmas de disponibilidad, CPU, reinicios y errores | Logs JSON, métricas por ruta y código, grafo de servicios y trazas |

## 1.3 Integración en el pipeline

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

## 1.4 Métricas, umbrales y acciones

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

## 1.5 Decisiones técnicas tomadas en la EP3

> ✍️ **ESCRIBE AQUÍ (tuyo, sin IA):** las columnas "Observación" y "Decisión" describen lo que se hizo. En la última columna explica **por qué** esa decisión fue la correcta y qué efecto tuvo, con tus palabras. Es lo que el docente te preguntará.

| Observación (hecho comprobado) | Decisión implementada | ✍️ Tu justificación (sin IA) |
|---|---|---|
| El registro de SQL (`show-sql`) imprimía consultas en varias líneas | Desactivarlo y usar logs JSON en Kubernetes | _(escribe aquí)_ |
| La única sonda `/actuator/health` incluía la base de datos: una caída de PostgreSQL reiniciaba la aplicación | Separar *liveness* y *readiness* (con base de datos) | _(escribe aquí)_ |
| El tiempo de espera de conexión por defecto superaba el del gateway | Reducirlo a 10 s | _(escribe aquí)_ |
| Los controladores de errores no dejaban registro | Registrar `WARN` sin datos sensibles | _(escribe aquí)_ |
| El namespace `restricted` es incompatible con el init privilegiado de Istio | Instalar Istio CNI | _(escribe aquí)_ |
| Con sidecar, el contenedor que esperaba a PostgreSQL dejaba de ser fiable | Eliminarlo y apoyarse en sondas | _(escribe aquí)_ |
| Había una clave JWT y una contraseña versionadas en `k8s/` | Crear el Secret desde GitHub Secrets y agregar gitleaks | _(escribe aquí)_ |
| El material de clase usa `istioctl` 1.26.2 con addons 1.20 | Una sola versión (1.31.4) compatible con EKS 1.35 | _(escribe aquí)_ |
| El material publica Kiali con un LoadBalancer | Acceder con `istioctl dashboard` | _(escribe aquí)_ |
| El material usa `us-east-1`, donde la política (SCP) de la organización deniega EKS | Desplegar en `us-east-2` en vez de relajar la política | _(escribe aquí)_ |

**Caso real de bloqueo (28-11-2026, PR #34):** Snyk detuvo el pipeline por 14 vulnerabilidades (7 críticas y 7 altas) en el driver de PostgreSQL y en componentes de Spring. Las etapas siguientes se omitieron y el merge quedó bloqueado ([captura](docs/evidencias/ie6-falla-dependencia.png)). En vez de ignorar los avisos se actualizó Spring Boot de 4.1.2 a 4.1.3 y el driver de 42.7.14 a 42.7.15, y se repitieron las pruebas.

**✍️ Revisión por pares (escribe aquí, sin IA):** el ruleset no exige la aprobación de otra persona. Explica por qué y qué controles lo compensan. Hay una sección equivalente en [`docs/flujo-de-trabajo-git.md`](docs/flujo-de-trabajo-git.md#7-revisión-de-los-cambios).

_(escribe aquí)_

### Operación en producción (28-11-2026)

**Rollback (ejecución #44):** se desplegó a propósito una URL de base de datos inválida. Las réplicas nuevas nunca quedaron listas, el despliegue agotó su espera, el pipeline volvió a la revisión anterior, publicó el fallo en el dashboard y abrió el issue #38. Las réplicas anteriores siguieron atendiendo.

**Incidente de base de datos:** al detener PostgreSQL, las réplicas dejaron de estar listas (`1/2`), se registraron 16 eventos `ERROR` y la alarma `sanosysalvos-errores-log` envió un correo cerca de un minuto después. Al restablecer la base de datos el servicio se recuperó sin reiniciar la aplicación.

| Lo observado durante el incidente | Decisión implementada | ✍️ Tu justificación (sin IA) |
|---|---|---|
| Los errores internos llegaban al cliente como **403** en vez de 500: la seguridad bloqueaba el reenvío a `/error`. El gate de errores 5xx no los habría detectado | Permitir ese reenvío interno y agregar una prueba | _(escribe aquí)_ |
| La alarma de disponibilidad **no saltó**: contaba pods en ejecución, aunque no pudieran atender | Medir réplicas **listas** (`replicas_ready`) en la alarma y el dashboard | _(escribe aquí)_ |

## 1.6 Mejora continua

El ciclo es: **medir** (pipeline y clúster), **detectar** (dashboard y alarmas), **diagnosticar** (logs, Kiali, trazas), **corregir** (Pull Request que vuelve a pasar por todos los controles) y **comprobar** (la tendencia en el dashboard).

### ✍️ Mejoras siguientes (escribe aquí, sin IA)

> ¿Qué mejorarías del proyecto y por qué? Piensa en lo que viste fallar o faltar (alarmas, pruebas, seguridad, costos).

_(escribe aquí)_

## 1.7 Evidencias

Las capturas están en [`docs/evidencias/`](docs/evidencias/README.md).

| IE | Evidencia |
|---|---|
| IE1 Monitoreo y logs | [Grupo de logs](docs/evidencias/ie1-logs-cloudwatch.png) · [errores en Logs Insights](docs/evidencias/ie1-logs-insights-errores.png) · [Grafana](docs/evidencias/ie1-grafana.png) · [Prometheus](docs/evidencias/ie1-prometheus.png) · [resumen en Kiali](docs/evidencias/ie1-kiali-resumen.png) · [alarma](docs/evidencias/ie1-alarma.png) · [correo](docs/evidencias/ie1-correo-sns.png) · [pods sin base de datos](docs/evidencias/ie1-pods-sin-base.png) |
| IE2 Despliegue orquestado | [Pipeline hasta EKS](docs/evidencias/ie2-pipeline-verde.png) · [nodos](docs/evidencias/ie2-nodos-ec2.png) · [servicio y mTLS en Kiali](docs/evidencias/ie2-kiali-grafo.png) · [grafo de tráfico](docs/evidencias/ie2-kiali-trafico.png) · [traza en Jaeger](docs/evidencias/ie2-jaeger.png) |
| IE3 Dashboards | [Dashboard](docs/evidencias/ie3-dashboard.png) · [dashboard durante el incidente](docs/evidencias/ie3-dashboard-incidente.png) · [datos del despliegue en el pipeline](docs/evidencias/ie3-resumen-pipeline.png) |
| IE5 Cumplimiento | [Ruleset](docs/evidencias/ie5-ruleset.png) · [sus reglas](docs/evidencias/ie5-ruleset-reglas.png) · [auditoría](docs/evidencias/ie5-auditoria.png) · [SonarCloud](docs/evidencias/ie5-sonar.png) · [pipeline aprobado](docs/evidencias/ie5-pipeline-verde.png) |
| IE6 Detención ante fallas | [Snyk bloquea](docs/evidencias/ie6-falla-dependencia.png) · [auditoría bloquea](docs/evidencias/ie6-falla-politica.png) · [pipeline detenido en producción](docs/evidencias/ie6-pipeline-rollback.png) · [pasos del rollback](docs/evidencias/ie6-rollback-log.png) · [resumen del rollback](docs/evidencias/ie6-rollback.png) · [issue automático](docs/evidencias/ie6-issue.png) |

## 1.8 Declaración de uso de inteligencia artificial

Se utilizó **Claude** (Anthropic), mediante Claude Code, como apoyo en:

- el análisis de la rúbrica y del material, y la planificación del trabajo;
- el código, el pipeline, los scripts, los manifiestos de Kubernetes, la configuración de observabilidad y las pruebas;
- la redacción y estructura de la documentación técnica descriptiva (README y `docs/`), incluidas las tablas de modelos de ramificación y de comandos.

**No se utilizó IA** para las secciones marcadas con ✍️ (conclusiones, reflexión personal, justificaciones técnicas y mejoras): las escribe el autor.

Todo el contenido generado con IA fue revisado y validado por el autor, que es responsable de lo entregado.

La cita sigue el formato APA adaptado que indica la biblioteca de DUOC (https://bibliotecas.duoc.cl/uso-etico-de-ia).

**Cita en el texto:** (Anthropic, 2026)

**Referencia**

Anthropic. (2026). *Claude Sonnet 5.5* (versión de diciembre) [Modelo Grande de Lenguaje]. https://claude.ai

## 1.9 Conclusiones

> ✍️ **ESCRIBE AQUÍ (tuyo, sin IA).** La rúbrica exige una reflexión personal sin IA en las conclusiones.

### Conclusiones

> Qué lograste con el proyecto en el semestre (EP1, EP2, EP3), qué demuestra el pipeline y qué aprendiste de la automatización. Piensa en cómo cambió el proyecto de una etapa a otra.

_(escribe aquí)_

### Reflexión personal: Rodrigo Baeza

> Tu aprendizaje y tu contribución. Preguntas guía:
> - ¿Qué te mostró la observabilidad que no habrías visto antes?
> - ¿Qué fue lo más difícil y cómo lo resolviste?
> - ¿Qué harías distinto?
> - ¿Qué parte del trabajo fue tuya y cuál se apoyó en IA?

_(escribe aquí)_

---

# Parte 2. Documentación técnica

## 2.1 Mapa de la rúbrica

| IE | Qué se pide | Dónde está |
|---|---|---|
| **IE1** Monitoreo y logs | Logs, métricas de uso, errores y disponibilidad | Micrometer + Prometheus, Grafana, Kiali, Jaeger; CloudWatch Logs y alarmas ([sección 2.5](#25-observabilidad)) |
| **IE2** Despliegue orquestado en la nube | Kubernetes con observabilidad automatizada | [`infra/`](infra), [`k8s/`](k8s), [`observability/`](observability), job `deploy-eks` |
| **IE3** Dashboards y métricas | Tiempo de despliegue, cobertura, recursos y errores, integrados al CI/CD | [`dashboard.json`](observability/aws/dashboard.json), [`publish-metrics.sh`](scripts/publish-metrics.sh) |
| **IE4** Documentación | Integración y decisiones que permite | Este README y su [informe](#parte-1-informe-ep3) |
| **IE5** Cumplimiento | Políticas automatizadas | SonarCloud, Snyk, gitleaks, [auditoría propia](scripts/audit_compliance.py), [ruleset de ramas](.github/rulesets/main-develop.json), Dependabot |
| **IE6** Detención ante fallas | El pipeline se interrumpe y protege producción | Gates encadenados, aprobación de `production`, smoke test, gate de errores y rollback |

## 2.2 Arquitectura

```mermaid
flowchart LR
    U[Cliente] --> LB[Balanceador AWS]
    subgraph EKS["Amazon EKS · 2 nodos t3.large"]
        subgraph IS["istio-system"]
            GW[Istio Ingress Gateway]
            PR[Prometheus]
            GR[Grafana]
            KI[Kiali]
            JA[Jaeger]
        end
        subgraph NS["namespace sanosysalvos · Pod Security restricted · mTLS estricto"]
            APP["geolocation-service ×2-6<br/>app + sidecar"]
            DB[("PostgreSQL<br/>app + sidecar · volumen EBS")]
        end
        CWA[CloudWatch Agent + Fluent Bit]
    end
    LB --> GW --> APP --> DB
    PR -. métricas .-> APP
    PR -. métricas .-> DB
    GR --> PR
    KI --> PR
    APP -. trazas .-> JA
    CWA -. logs y métricas .-> CW[(CloudWatch<br/>Logs · Alarmas · Dashboard)]
    CW --> SNS[SNS: correo]
    GH[GitHub Actions] -- OIDC --> EKS
    GH -- métricas del pipeline --> CW
```

## 2.3 Ejecución local

Requisitos: Java 21, Maven 3.9+, Docker con Compose v2.

```bash
# Compilar, probar y verificar cobertura (mismo comando que usa el pipeline).
# Incluye las pruebas de integración, que levantan PostgreSQL en un contenedor: requiere Docker encendido
mvn clean verify

# Levantar todo (gateway nginx + 2 réplicas + PostgreSQL)
docker compose up -d --build --wait

# Probar: salud, seguridad JWT, CRUD y GeoJSON
bash scripts/smoke-test.sh http://localhost:8082

# Generar tráfico y ver las métricas de una réplica
bash scripts/generate-traffic.sh http://localhost:8082 30
docker compose exec geolocation-service wget -qO- http://localhost:8082/actuator/prometheus

# Auditoría de cumplimiento (requiere kubectl, Python y PyYAML)
bash scripts/audit-compliance.sh

# Apagar y borrar datos
docker compose down -v
```

La configuración se parametriza con variables de entorno (ver [`.env.example`](.env.example)). La clave JWT de ejemplo de Compose es **solo para desarrollo**: la aplicación no tiene valor por defecto.

## 2.4 Pipeline CI/CD

Archivo: [`.github/workflows/ci-cd.yml`](.github/workflows/ci-cd.yml). Se ejecuta en `push` y Pull Requests a `main` y `develop`, y manualmente (`workflow_dispatch`).

```mermaid
flowchart LR
    A[snyk-scan] --> C
    B[test<br/>JaCoCo 80 %] --> C[sonar-analysis]
    C --> E[build-image]
    D[validate-k8s] --> E
    S1[secret-scan<br/>gitleaks] --> E
    S2[policy-audit] --> E
    E --> F[scan-image] --> G[publish-image] --> H[deploy<br/>staging] --> I{{Aprobación}} --> J[deploy-eks<br/>production]
    J -- smoke test o errores > 5 % --> R[Rollback automático]
    J --> M[(Métricas y dashboard)]
```

| Job | Qué hace | Detiene el pipeline si... |
|---|---|---|
| `snyk-scan` | Vulnerabilidades en dependencias | Severidad **high** o superior |
| `test` | Pruebas y cobertura | Falla una prueba o la cobertura de líneas es **< 80 %** |
| `sonar-analysis` | Análisis estático y quality gate (en Pull Requests) | No se cumple el quality gate |
| `validate-k8s` | Renderiza `k8s/` y valida esquemas, incluidos los CRDs de Istio | Un manifiesto es inválido |
| `secret-scan` | gitleaks sobre todo el historial | Se detecta un secreto |
| `policy-audit` | 13 controles de cumplimiento | Falla cualquier control |
| `commit-lint` | Solo en Pull Requests: sus commits siguen Conventional Commits | Un commit no cumple el formato |
| `build-image` | Construye la imagen (con pruebas) | Falla el build |
| `scan-image` | Snyk Container | Vulnerabilidad **critical** |
| `publish-image` | Publica la imagen ya escaneada | Falla el push |
| `deploy` | Staging con Docker Compose: trazabilidad, **pruebas de aceptación**, métricas y escalado. Si fallan, no se llega a producción | Falla cualquier verificación |
| `deploy-eks` | Observabilidad, despliegue en EKS, smoke test y gate de errores | Falla cualquier paso (hace **rollback**) |
| `notify-failure` | Abre un issue con los jobs fallidos | (Solo se ejecuta ante fallas fuera de un PR) |

La imagen se construye, escanea y publica en jobs separados y viaja como artefacto: lo escaneado es exactamente lo publicado.

### Tipos de prueba

| Tipo | Cantidad | Dónde corre | Qué verifica |
|---|:-:|---|---|
| Unitarias (JUnit, Mockito, MockMvc) | 87 | Etapa `test` del Dockerfile y job `test` | Servicios, controladores y seguridad aislados, con cobertura mínima de 80 % |
| Integración (Testcontainers) | 5 | Job `test` (`mvn verify`, plugin failsafe) | La aplicación completa contra un PostgreSQL real: seguridad JWT, JPA, Flyway, GeoJSON e integridad referencial |
| Aceptación (`scripts/smoke-test.sh`) | 6 pasos | Staging y producción, antes de dar por buena la versión | Salud, rechazo sin token (403) y con token inválido (401), CRUD y GeoJSON sobre el servicio desplegado |

Las pruebas de integración no corren dentro de la construcción de la imagen porque esa etapa no tiene Docker; por eso se separan de las unitarias (`*IT.java` frente a `*Test.java`).

## 2.5 Observabilidad

El monitoreo responde si el sistema funciona; la observabilidad permite explicar por qué no. Se cubren sus tres pilares:

| Pilar / necesidad | Herramienta | Cómo se ve |
|---|---|---|
| Métricas de uso (aplicación y JVM) | Micrometer → `/actuator/prometheus` → Prometheus | Grafana, Prometheus |
| Métricas de tráfico (RPS, latencia, códigos) | Sidecars de Istio | Kiali, Grafana |
| Uso de CPU y memoria | CloudWatch Container Insights | Dashboard CloudWatch |
| Logs centralizados (JSON) | Fluent Bit → CloudWatch Logs (retención 7 días) | `/aws/containerinsights/sanosysalvos-eks/application` |
| Errores | Filtros de métrica sobre logs `ERROR` y `WARN` | Dashboard y alarma |
| Disponibilidad | Sondas de Kubernetes y réplicas en ejecución | Dashboard y alarma |
| Trazas distribuidas | Istio → Jaeger | `istioctl dashboard jaeger` |
| Pipeline (tiempo de build, de pruebas y de CI, duración del despliegue, lead time, fallos, cobertura) | `publish-metrics.sh` → CloudWatch | Dashboard CloudWatch |

**Alarmas** (a SNS, tema `NotificacionPorCorreo`): CPU de nodos ≥ 80 %, CPU de la aplicación ≥ 80 % de su límite, 3 o más reinicios, menos de 2 réplicas y 5 o más errores en 5 minutos.

Las consolas **no se exponen a internet**: se abren con `istioctl dashboard kiali|grafana|prometheus|jaeger`.

## 2.6 Cumplimiento y bloqueos

| Política | Herramienta | Momento |
|---|---|---|
| Dependencias sin vulnerabilidades altas | Snyk, Dependabot | Cada cambio y semanalmente |
| Calidad y seguridad del código | SonarCloud (quality gate) | Pull Requests |
| Cobertura mínima 80 % | JaCoCo | Cada cambio |
| Sin secretos en el repositorio | gitleaks ([política](.gitleaks.toml)) | Cada cambio, todo el historial |
| Imágenes sin vulnerabilidades críticas | Snyk Container | Antes de publicar |
| Configuración segura | [`audit_compliance.py`](scripts/audit_compliance.py) | Cada cambio |
| Nadie escribe directo en `main` o `develop` | [Ruleset](.github/rulesets/main-develop.json): PR obligatorio, checks obligatorios, conversaciones resueltas, sin force push ni borrado. Sin aprobación de terceros: no hay un segundo revisor disponible | Siempre |
| Producción requiere autorización | Environment `production` | Antes de desplegar en EKS |

Controles de la auditoría: C01 versiones fijas · C02 requests y limits · C03 sin privilegios · C04 sondas · C05 sin secretos en manifiestos · C06 secretos solo por entorno · C07 imagen no-root · C08 excepciones vigentes · C09 workflows con permisos mínimos · C10 Dependabot · C11 mTLS estricto · C12 ruleset coherente con el pipeline · C13 protección de ramas activa.

**Excepción documentada:** `jaxb-core` 4.0.9 (XXE, alto) en [`.snyk`](.snyk), sin versión corregida y no alcanzable; vence el 2027-01-31 y la auditoría falla cuando expire.

### Controles de la auditoría y normas de referencia

Referencias orientativas para vincular cada control con normas y guías del sector. Confirma su aplicabilidad con el material de la asignatura.

| Control | Norma o guía de referencia |
|---|---|
| C01 Imágenes con versión fija | OWASP Top 10 2021 A06 (componentes vulnerables y desactualizados); NIST SP 800-190 (seguridad de contenedores); NIST SSDF PW.4 |
| C02 Requests y limits | NIST SP 800-190 (aislamiento de recursos); CIS Kubernetes Benchmark |
| C03 Contenedores sin privilegios | Kubernetes Pod Security Standards (perfil *restricted*); CIS Docker Benchmark; NIST SP 800-190 |
| C04 Sondas de disponibilidad | Buena práctica de Kubernetes (*probes*); sin norma formal asociada |
| C05 y C06 Sin secretos en manifiestos ni valores por defecto | OWASP ASVS v4 V2.10.4; CWE-798 (credenciales incrustadas); NIST SSDF PS.1 |
| C07 Imagen con usuario sin privilegios | CIS Docker Benchmark (sección de imágenes y construcción) |
| C08 Excepciones vigentes y justificadas | NIST SSDF RV.2; ISO/IEC 27001:2022 A.8.8 (gestión de vulnerabilidades técnicas) |
| C09 Workflows con permisos mínimos y acciones versionadas | OpenSSF Scorecard (*Token-Permissions* y *Pinned-Dependencies*); guía de endurecimiento de GitHub Actions |
| C10 Actualización automática de dependencias | OWASP Top 10 2021 A06; NIST SSDF RV.1; ISO/IEC 27001:2022 A.8.8 |
| C11 Namespace restringido y mTLS estricto | NIST SP 800-207 (Zero Trust); NIST SP 800-190 |
| C12 y C13 Protección de ramas | NIST SSDF PS.1; ISO/IEC 27001:2022 A.8.4 (acceso al código fuente) y A.8.32 (gestión de cambios); OpenSSF Scorecard (*Branch-Protection*) |
| Snyk, SonarCloud y gitleaks en el pipeline | OWASP Top 10 2021 A06; NIST SSDF PW.7 y PW.8; CWE-798 |

## 2.7 Despliegue en AWS paso a paso

Requisitos: AWS CLI con un usuario IAM que pueda usar EKS, `eksctl`, `kubectl`. La región es **us-east-2** (la política de la organización solo permite allí estos servicios).

> El clúster **genera costo mientras exista** (aproximadamente US$0,35 por hora). Al terminar, ejecutar `bash infra/destroy.sh`.

```bash
# 1. Crear el clúster (15 a 20 minutos)
eksctl create cluster -f infra/eksctl-cluster.yaml

# 2. Dar acceso a GitHub Actions por OIDC (una sola vez)
bash infra/bootstrap-aws.sh
```

3. En GitHub, **Settings → Secrets and variables → Actions**:

| Tipo | Nombre | Valor |
|---|---|---|
| Secret | `SYNK` | Token de Snyk |
| Secret | `TOKENINGDEVOPS` | Token de SonarCloud |
| Secret | `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `DOCKERHUB_REPONAME` | Cuenta y repositorio de DockerHub (público) |
| Variable | `AWS_ROLE_ARN`, `AWS_REGION`, `EKS_CLUSTER_NAME` | Los imprime `bootstrap-aws.sh` |
| Variable | `ALERT_EMAIL` | Correo para las alarmas (confirmar la suscripción) |
| Variable | `EKS_DEPLOY_ENABLED` | `true` mientras exista el clúster |
| Secret del environment `production` | `DB_PASSWORD` | `openssl rand -hex 16` (no cambiarlo con el volumen ya creado) |
| Secret del environment `production` | `JWT_SECRET` | `openssl rand -base64 48` |

4. **Settings → Environments → production**: agregar revisores obligatorios.
5. **Settings → Rules → Rulesets → Import a ruleset**: subir [`.github/rulesets/main-develop.json`](.github/rulesets/main-develop.json).
6. Ejecutar el pipeline en `main`, o manualmente con **Run workflow**.

Comprobaciones y demostraciones:

```bash
kubectl -n sanosysalvos get pods            # cada pod 2/2: aplicación + sidecar
istioctl dashboard kiali                    # grafo ingress → servicio → postgres
bash observability/demo/incident.sh db-down # provoca errores y alarma (db-up para restablecer)
bash observability/demo/incident.sh fault-on # errores 503 inyectados (fault-off para quitar)
```

Rollback: ejecutar el workflow manualmente marcando **simulate_failure**. El despliegue roto no recibe tráfico (`maxUnavailable: 0`) y el pipeline vuelve a la revisión anterior.

## 2.8 Contenedores y orquestación

**Dockerfile multi-stage** (`dependencies → test → compile → prod`): si una prueba falla, la imagen no se construye. La imagen final es `eclipse-temurin:21-jre-alpine`, con parches del sistema operativo, usuario `10001` sin privilegios, `HEALTHCHECK` y labels OCI con el commit.

**Docker Compose** ([`docker-compose.yml`](docker-compose.yml)): gateway nginx → N réplicas → PostgreSQL, con healthchecks encadenados, límites de recursos y contenedores endurecidos. Es el entorno de staging.

**Kubernetes** ([`k8s/`](k8s)):

| Recurso | Configuración relevante |
|---|---|
| `Deployment` | 2 réplicas, `RollingUpdate` sin caída, sondas separadas de *liveness* y *readiness*, requests y limits, no-root, sistema de archivos de solo lectura |
| `HorizontalPodAutoscaler` | 2 a 6 réplicas por CPU 70 % y memoria 80 % |
| `PodDisruptionBudget` | `minAvailable: 1` |
| `StatefulSet` PostgreSQL | Volumen EBS `gp3` cifrado |
| `NetworkPolicy` | PostgreSQL solo acepta a la aplicación y la recolección de métricas |
| `Namespace` | Pod Security `restricted` e inyección de Istio |
| `Gateway`, `VirtualService` | Solo `/api` y `/actuator/health` son públicos |
| `PeerAuthentication` | mTLS estricto |
| `ConfigMap` / `Secret` | El Secret lo crea el pipeline; no se versiona |

## 2.9 Trazabilidad

```
commit (SHA)
  └─> imagen DockerHub, tag sha-<7> + label OCI revision = SHA
        └─> digest inmutable en el resumen del pipeline
              └─> staging: se verifica que cada contenedor tenga ese commit
                    └─> production: se verifica la imagen del Deployment y se registran duración y lead time
```

No se despliega `latest`. Los entornos `staging` y `production` de GitHub guardan el historial de despliegues.

## 2.10 Estrategia de ramas

GitFlow simplificado: `main` (producción), `develop` (integración, staging), `feature/*` y `fix/*` desde `develop`, `hotfix/*` desde `main`. Todo entra por Pull Request con 7 checks automáticos.

| Documento | Contenido |
|---|---|
| [`docs/flujo-de-trabajo-git.md`](docs/flujo-de-trabajo-git.md) | Comparación de modelos, propósito de cada rama, ciclos de feature y hotfix con comandos, trazabilidad y evidencia |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Nombres de ramas, Conventional Commits, normas de Pull Request, versionado y calidad |
| [`.github/pull_request_template.md`](.github/pull_request_template.md) | Plantilla de Pull Request |
| [`.github/CODEOWNERS`](.github/CODEOWNERS) | Responsables de revisión |

```
src/            código y pruebas
k8s/            manifiestos Kubernetes (kustomize)
infra/          clúster EKS, acceso OIDC y borrado
observability/  Istio, CloudWatch, dashboard y demostraciones
scripts/        smoke test, tráfico, verificación, métricas y auditoría
deploy/         gateway nginx de staging
docs/           flujo de trabajo Git y evidencias
.github/        workflow, ruleset y Dependabot
```

## 2.11 Equipo y uso de IA

- **Curso:** DOY0101 - Ingeniería DevOps, DUOC UC
- **Integrante:** Rodrigo Baeza

La declaración y cita del uso de inteligencia artificial está en el [informe](#18-declaración-de-uso-de-inteligencia-artificial).

## 2.12 Mapa de la rúbrica del examen (EFT)

| IE | Qué se pide | Dónde está |
|---|---|---|
| IE1 Modelos de ramificación | Identificar modelos y su aplicabilidad | [Comparación de GitFlow, GitHub Flow y trunk-based](docs/flujo-de-trabajo-git.md#1-modelos-de-ramificación) |
| IE2 Ramas estructuradas y justificadas | Estrategia de ramas y su justificación | [Ramas del proyecto](docs/flujo-de-trabajo-git.md#2-modelo-usado-en-este-proyecto) y la justificación escrita por el autor en ese mismo apartado |
| IE3 Flujo colaborativo con Git | Comandos y trazabilidad | [Ciclos de feature y hotfix](docs/flujo-de-trabajo-git.md#3-ciclo-de-una-feature) y [evidencia en el historial](docs/flujo-de-trabajo-git.md#evidencia-en-el-repositorio) |
| IE4 Flujos DevOps | CI/CD completo | [Pipeline](#24-pipeline-cicd) y [arquitectura](#22-arquitectura) |
| IE5 Convenciones | Commits, ramas, PR y normas | [`CONTRIBUTING.md`](CONTRIBUTING.md), [plantilla de PR](.github/pull_request_template.md) y el job `commit-lint` |
| IE6 Contenedores | Dockerfile y buenas prácticas | [Contenedores y orquestación](#28-contenedores-y-orquestación) y [`Dockerfile`](Dockerfile) |
| IE7 Pruebas en CI | Unitarias e integración | [Tipos de prueba](#tipos-de-prueba) |
| IE8 Escalabilidad y seguridad | Autoscaling, balanceo, escaneo y secretos | HPA y balanceo en [Contenedores y orquestación](#28-contenedores-y-orquestación); [cumplimiento y bloqueos](#26-cumplimiento-y-bloqueos) |
| IE9 Despliegue y trazabilidad | Despliegue automático trazable | [Trazabilidad](#29-trazabilidad) |
| IE10 Orquestación | Kubernetes y Compose | [Contenedores y orquestación](#28-contenedores-y-orquestación) |
| IE11 Monitoreo y logging | Métricas, logs, trazas y alertas | [Observabilidad](#25-observabilidad) |
| IE12 Métricas y dashboards | Build, cobertura, errores y disponibilidad | [Observabilidad](#25-observabilidad) y [`dashboard.json`](observability/aws/dashboard.json) |
| IE13 Cumplimiento y auditoría | Auditoría automatizada y normas | [Controles y normas de referencia](#controles-de-la-auditoría-y-normas-de-referencia) y [`audit_compliance.py`](scripts/audit_compliance.py) |
