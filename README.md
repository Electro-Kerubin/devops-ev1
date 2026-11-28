# Sanosysalvos - Geolocation Service

Microservicio de geolocalización de la plataforma Sanosysalvos (Spring Boot 4.1, Java 21, PostgreSQL, JWT).
El repositorio incluye el **pipeline CI/CD en GitHub Actions**, el despliegue en **Kubernetes sobre AWS (EKS)** con **observabilidad automatizada** y las **políticas de cumplimiento** que detienen el pipeline ante fallas críticas.

Evaluación Parcial 3 de DOY0101 - Ingeniería DevOps (DuocUC). El detalle de la integración, las decisiones y la evidencia están en el **[informe](docs/informe.md)**.

> El repositorio de la imagen y algunas carpetas usan el nombre `sanosysalvos-imagenes-service`; el servicio que contiene es `geolocation-service`.

## Contenido

1. [Mapa de la rúbrica](#1-mapa-de-la-rúbrica)
2. [Arquitectura](#2-arquitectura)
3. [Ejecución local](#3-ejecución-local)
4. [Pipeline CI/CD](#4-pipeline-cicd)
5. [Observabilidad](#5-observabilidad)
6. [Cumplimiento y bloqueos](#6-cumplimiento-y-bloqueos)
7. [Despliegue en AWS paso a paso](#7-despliegue-en-aws-paso-a-paso)
8. [Contenedores y orquestación](#8-contenedores-y-orquestación)
9. [Trazabilidad](#9-trazabilidad)
10. [Estrategia de ramas](#10-estrategia-de-ramas)
11. [Equipo y uso de IA](#11-equipo-y-uso-de-ia)

---

## 1. Mapa de la rúbrica

| IE | Qué se pide | Dónde está |
|---|---|---|
| **IE1** Monitoreo y logs | Logs, métricas de uso, errores y disponibilidad | Micrometer + Prometheus, Grafana, Kiali, Jaeger; CloudWatch Logs y alarmas ([sección 5](#5-observabilidad)) |
| **IE2** Despliegue orquestado en la nube | Kubernetes con observabilidad automatizada | [`infra/`](infra), [`k8s/`](k8s), [`observability/`](observability), job `deploy-eks` |
| **IE3** Dashboards y métricas | Tiempo de despliegue, cobertura, recursos y errores, integrados al CI/CD | [`dashboard.json`](observability/aws/dashboard.json), [`publish-metrics.sh`](scripts/publish-metrics.sh) |
| **IE4** Documentación | Integración y decisiones que permite | Este README y el [informe](docs/informe.md) |
| **IE5** Cumplimiento | Políticas automatizadas | SonarCloud, Snyk, gitleaks, [auditoría propia](scripts/audit_compliance.py), [ruleset de ramas](.github/rulesets/main-develop.json), Dependabot |
| **IE6** Detención ante fallas | El pipeline se interrumpe y protege producción | Gates encadenados, aprobación de `production`, smoke test, gate de errores y rollback |

---

## 2. Arquitectura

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

---

## 3. Ejecución local

Requisitos: Java 21, Maven 3.9+, Docker con Compose v2.

```bash
# Compilar, probar y verificar cobertura (mismo comando que usa el pipeline)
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

---

## 4. Pipeline CI/CD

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
| `build-image` | Construye la imagen (con pruebas) | Falla el build |
| `scan-image` | Snyk Container | Vulnerabilidad **critical** |
| `publish-image` | Publica la imagen ya escaneada | Falla el push |
| `deploy` | Staging con Docker Compose: trazabilidad, smoke test, métricas y escalado | Falla cualquier verificación |
| `deploy-eks` | Observabilidad, despliegue en EKS, smoke test y gate de errores | Falla cualquier paso (hace **rollback**) |
| `notify-failure` | Abre un issue con los jobs fallidos | (Solo se ejecuta ante fallas fuera de un PR) |

La imagen se construye, escanea y publica en jobs separados y viaja como artefacto: lo escaneado es exactamente lo publicado.

---

## 5. Observabilidad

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
| Pipeline (duración, lead time, fallos, cobertura) | `publish-metrics.sh` → CloudWatch | Dashboard CloudWatch |

**Alarmas** (a SNS, tema `NotificacionPorCorreo`): CPU de nodos ≥ 80 %, CPU de la aplicación ≥ 80 % de su límite, 3 o más reinicios, menos de 2 réplicas y 5 o más errores en 5 minutos.

Las consolas **no se exponen a internet**: se abren con `istioctl dashboard kiali|grafana|prometheus|jaeger`.

---

## 6. Cumplimiento y bloqueos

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

---

## 7. Despliegue en AWS paso a paso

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

---

## 8. Contenedores y orquestación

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

---

## 9. Trazabilidad

```
commit (SHA)
  └─> imagen DockerHub, tag sha-<7> + label OCI revision = SHA
        └─> digest inmutable en el resumen del pipeline
              └─> staging: se verifica que cada contenedor tenga ese commit
                    └─> production: se verifica la imagen del Deployment y se registran duración y lead time
```

No se despliega `latest`. Los entornos `staging` y `production` de GitHub guardan el historial de despliegues.

---

## 10. Estrategia de ramas

GitFlow: `main` (producción), `develop` (integración), `feature/*` y `bugfix/*` desde `develop`, `release/*` y `hotfix/*` desde `main`. Todo entra por Pull Request. Commits convencionales: `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`.

```
src/            código y pruebas
k8s/            manifiestos Kubernetes (kustomize)
infra/          clúster EKS, acceso OIDC y borrado
observability/  Istio, CloudWatch, dashboard y demostraciones
scripts/        smoke test, tráfico, verificación, métricas y auditoría
deploy/         gateway nginx de staging
docs/           informe y evidencias
.github/        workflow, ruleset y Dependabot
```

---

## 11. Equipo y uso de IA

- **Curso:** DOY0101 - Ingeniería DevOps, DUOC UC
- **Integrantes:** Rodrigo Baeza y _(completar nombre de la pareja)_

La declaración y cita del uso de inteligencia artificial está en el [informe](docs/informe.md#8-declaración-de-uso-de-inteligencia-artificial).
