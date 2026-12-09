# Guía de contribución

Normas para trabajar en este repositorio. El modelo de ramas y los ciclos completos están en [`docs/flujo-de-trabajo-git.md`](docs/flujo-de-trabajo-git.md).

## 1. Ramas

| Prefijo | Uso | Nace de | Vuelve a |
|---|---|---|---|
| `feature/` | Funcionalidad o mejora | `develop` | `develop` |
| `fix/` | Corrección no urgente | `develop` | `develop` |
| `hotfix/` | Corrección urgente de producción | `main` | `main` y `develop` |

- Nombre en minúsculas, con guiones y una descripción corta: `feature/metrica-tiempo-build`.
- Una rama por cambio. Se borra al fusionar.
- Nadie escribe directo en `main` ni en `develop`.

## 2. Commits

Se usa [Conventional Commits](https://www.conventionalcommits.org/es/v1.0.0/):

```
tipo(ámbito opcional): descripción en imperativo, sin punto final
```

| Tipo | Cuándo |
|---|---|
| `feat` | Funcionalidad nueva |
| `fix` | Corrección de un error |
| `docs` | Solo documentación |
| `refactor` | Cambio interno sin alterar el comportamiento |
| `test` | Pruebas |
| `ci` | Pipeline y automatización |
| `build` | Dependencias y construcción |
| `chore` | Mantenimiento |
| `perf` | Mejora de rendimiento |
| `style` | Formato, sin cambios de lógica |

Reglas:
- Un commit hace un cambio completo y explica **qué** y **por qué** (en el cuerpo, si no es obvio).
- Nunca se suben contraseñas, tokens ni claves. El pipeline lo bloquea con gitleaks.
- El job `Convención de commits` revisa los commits de cada Pull Request.

## 3. Pull Requests

1. Abrir el PR hacia `develop` (o hacia `main` si es un `hotfix`).
2. Completar la plantilla: qué cambia, por qué, cómo se probó y riesgos.
3. Esperar los 7 checks en verde: SCA (Snyk), pruebas y cobertura, SAST (SonarCloud), manifiestos, secretos, auditoría y escaneo de imagen.
4. Resolver las conversaciones abiertas.
5. Fusionar con *Merge pull request* para conservar el historial.

## 4. Revisión y aprobaciones

- **Despliegue a producción:** exige aprobación manual en el entorno `production` de GitHub.
- **Pull Request:** ver la sección 7 de [`docs/flujo-de-trabajo-git.md`](docs/flujo-de-trabajo-git.md). Con más de un integrante se vuelve a exigir al menos una aprobación en el ruleset (`required_approving_review_count` en [`.github/rulesets/main-develop.json`](.github/rulesets/main-develop.json)).
- `CODEOWNERS` define quién debe revisar cada área.

## 5. Calidad

- Cobertura de líneas mínima: **80 %** (JaCoCo, falla el build).
- Las pruebas unitarias corren dentro de la construcción de la imagen; las de integración, en el pipeline.
- Antes de subir: `mvn clean verify`.

## 6. Versionado

Etiquetas semánticas `vMAYOR.MENOR.PARCHE` sobre `main`:
- `MAYOR`: cambios incompatibles.
- `MENOR`: funcionalidades nuevas compatibles.
- `PARCHE`: correcciones.

## 7. Secretos y configuración

- Los secretos viven en GitHub Secrets (por entorno) y en el Secret de Kubernetes que crea el pipeline.
- Ningún valor sensible tiene valor por defecto en `application.properties`.
- Las excepciones de seguridad se documentan en `.snyk` con razón y fecha de vencimiento.
