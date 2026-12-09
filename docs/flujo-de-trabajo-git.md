# Flujo de trabajo con Git

Documenta el modelo de ramificación del proyecto, el propósito de cada rama, el ciclo de una feature y de un hotfix, y la trazabilidad desde el commit hasta producción.

> Las tablas de modelos y comandos se redactaron con apoyo de IA (ver la declaración en el [README](../README.md#18-declaración-de-uso-de-inteligencia-artificial)). Las secciones marcadas con ✍️ son de autoría propia.

## 1. Modelos de ramificación

| | GitFlow | GitHub Flow | Trunk-based development |
|---|---|---|---|
| Ramas permanentes | `main` y `develop` | Solo `main` | Solo el tronco (`main`) |
| Ramas temporales | `feature/*`, `release/*`, `hotfix/*` | Una rama corta por cambio | Ramas muy cortas (horas) o commits directos al tronco |
| Integración | Las features se integran en `develop`; `main` solo recibe versiones estables | Pull Request directo a `main` | Integración continua al tronco varias veces al día |
| Despliegue | Por versión (`release`) y por parche (`hotfix`) | Cada merge a `main` se despliega | Cada commit al tronco puede desplegarse, con *feature flags* |
| Versionado | Etiquetas semánticas en `main` | Opcional | Opcional |
| Suele usarse en | Productos con versiones y varios entornos | Servicios web con despliegue continuo | Equipos con pruebas automatizadas muy sólidas |
| Ventajas | Separa lo estable de lo que se está integrando; los hotfix tienen un camino propio | Simple y rápido | Menos conflictos de integración; ciclo corto |
| Desventajas | Más ramas y más pasos; riesgo de que un hotfix no vuelva a `develop` | Sin rama de integración previa a producción | Exige muy buena automatización y disciplina |

## 2. Modelo usado en este proyecto

GitFlow simplificado, con un entorno por rama permanente:

| Rama | Tipo | Propósito | Entorno | Quién escribe |
|---|---|---|---|---|
| `main` | Permanente | Versión estable. Cada commit en `main` corresponde a una versión desplegable | Producción (EKS) | Solo por Pull Request desde `develop` o `hotfix/*` |
| `develop` | Permanente | Integración de los cambios ya revisados | Staging (Docker Compose) | Solo por Pull Request desde `feature/*`, `fix/*` o `main` |
| `feature/<tema>` | Temporal | Una funcionalidad o mejora nueva. Nace de `develop` y vuelve a `develop` | Ninguno (solo CI en el PR) | Quien desarrolla |
| `fix/<tema>` | Temporal | Corrección no urgente. Nace de `develop` | Ninguno | Quien desarrolla |
| `hotfix/<tema>` | Temporal | Corrección urgente de producción. Nace de `main`, vuelve a `main` **y** a `develop` | Ninguno | Quien desarrolla |
| `release/<versión>` | Temporal | Estabilización previa a una versión. No se ha usado: el despliegue sale directo de `develop` a `main` | — | — |
| `dependabot/*` | Automática | Actualizaciones de dependencias propuestas por Dependabot | Ninguno | Dependabot |

**Protección (ruleset de GitHub):** en `main` y `develop` no se escribe directo; todo entra por Pull Request con los 7 checks obligatorios (SCA, pruebas, SAST, manifiestos, secretos, auditoría y escaneo de imagen), sin *force push* ni borrado. Detalle en [`.github/rulesets/main-develop.json`](../.github/rulesets/main-develop.json).

**Versionado:** etiquetas semánticas `vMAYOR.MENOR.PARCHE` sobre `main` (por ejemplo `v1.0.0`).

### ✍️ ESCRIBE AQUÍ: ¿por qué este modelo y no otro? (sin IA)

> Explica con tus palabras por qué elegiste GitFlow frente a GitHub Flow y trunk-based. Apóyate en hechos de **este** proyecto. Preguntas guía:
> - ¿Qué entornos tiene el proyecto y cómo se relacionan con las ramas?
> - ¿Qué habría pasado con GitHub Flow, donde cada merge a `main` va a producción?
> - ¿Qué exigiría trunk-based que el proyecto no tiene hoy?
> - ¿Qué desventaja de GitFlow ya apareció aquí? (mira la sección 6)

_(escribe aquí)_

## 3. Ciclo de una feature

Todos los comandos se ejecutan en Git Bash dentro del repositorio.

```bash
# 1. Obtener el repositorio y situarse en la rama de integración
git clone https://github.com/Electro-Kerubin/devops-ev1.git
cd devops-ev1
git checkout develop
git pull origin develop

# 2. Crear la rama de trabajo
git checkout -b feature/<tema>

# 3. Hacer cambios y confirmarlos con la convención de commits
git add <archivos>
git commit -m "feat: descripcion breve del cambio"

# 4. Subir la rama
git push -u origin feature/<tema>

# 5. En GitHub: Pull Request de feature/<tema> hacia develop,
#    completar la plantilla y esperar los 7 checks en verde. Fusionar.

# 6. Limpiar
git checkout develop
git pull origin develop
git branch -d feature/<tema>
git push origin --delete feature/<tema>
```

## 4. Ciclo de un hotfix

```bash
# 1. Partir de producción
git checkout main
git pull origin main

# 2. Crear la rama de parche
git checkout -b hotfix/<tema>

# 3. Corregir y confirmar
git add <archivos>
git commit -m "fix: descripcion del parche urgente"
git push -u origin hotfix/<tema>

# 4. Pull Request hacia main. Al fusionar, el pipeline despliega la corrección.

# 5. Volver el parche a develop (obligatorio): Pull Request de main hacia develop
#    o, en local:
git checkout develop
git pull origin develop
git checkout -b fix/volver-hotfix-<tema>
git merge origin/main
git push -u origin fix/volver-hotfix-<tema>      # Pull Request hacia develop

# 6. Etiquetar la nueva versión parche
git checkout main
git pull origin main
git tag -a v1.0.1 -m "hotfix: descripcion"
git push origin v1.0.1
```

## 5. Trazabilidad

```
commit (convención Conventional Commits)
  └─> Pull Request (plantilla con descripción, pruebas y riesgos)
        └─> 7 checks automáticos + revisión
              └─> merge a develop (staging) y luego a main (production)
                    └─> imagen sha-<7 caracteres> + digest
                          └─> despliegue verificado y métricas en CloudWatch
                                └─> etiqueta vX.Y.Z y, si falla, issue automático
```

### Evidencia en el repositorio

| Qué | Dónde |
|---|---|
| Feature: validación de rango de coordenadas | PR #4 y #7 (`feature/validar-rango-coordenadas`) |
| Feature: campo de fecha de creación | PR #5 (`feature/agregar-fecha-creacion`) |
| Hotfix: mensaje de error de coordenada | PR #6 y #8 (`hotfix/fix-mensaje-error-coordenada`) |
| Pipeline CI/CD | PR #9 y #11 (`feature/pipeline-cicd`) |
| Correcciones del quality gate | PR #14, #15, #28 y #30 (`fix/sonar-gate-*`) |
| Observabilidad y cumplimiento (EP3) | PR #34 en adelante (`feature/ep3-observabilidad`) |
| Historial completo | `git log --oneline --graph --decorate origin/main` |

## 6. Lecciones registradas

- **Un hotfix no volvió a `develop`.** El parche del mensaje de error (PR #6 y #8) quedó en `main` y `develop` no lo tuvo hasta que se integró `main` en la rama de la EP3. Por eso el paso 5 del ciclo de hotfix es obligatorio.
- **Ramas antiguas sin borrar.** Quedaron ramas de PR ya fusionados. El paso 6 del ciclo de feature las elimina.
- **Commits fuera de convención.** 9 de los 52 commits propios no la siguen; el job `Convención de commits` los detecta en los Pull Requests desde ahora.

## 7. Revisión de los cambios

- Todo cambio pasa por un Pull Request con los 7 checks automáticos.
- La aprobación obligatoria **para desplegar** está en el entorno `production` de GitHub (revisor requerido antes de que corra `deploy-eks`).
- La aprobación obligatoria de un segundo revisor en el Pull Request **no está activada**: el proyecto lo desarrolla una sola persona.

### ✍️ ESCRIBE AQUÍ: justificación de esa excepción (sin IA)

> Explica con tus palabras por qué la revisión por pares no es obligatoria y qué controles la compensan. Preguntas guía:
> - ¿Qué impide hoy que un cambio malo llegue a producción aunque nadie lo revise?
> - ¿Qué pasaría si hubiera un segundo integrante?

_(escribe aquí)_
