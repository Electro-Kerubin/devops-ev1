# Evidencias

Guardar cada captura en esta carpeta con el nombre indicado, marcarla y enlazarla desde el [informe](../informe.md).

## IE1 Monitoreo y logs
- [ ] `ie1-logs-cloudwatch.png` — log group con eventos JSON de la aplicación
- [ ] `ie1-logs-insights-errores.png` — consulta de errores y advertencias
- [ ] `ie1-grafana.png` — dashboard de servicio de Istio con tráfico
- [ ] `ie1-prometheus.png` — consulta de `http_server_requests_seconds_count`
- [ ] `ie1-alarma.png` — alarma en estado de alerta (`incident.sh db-down`)
- [ ] `ie1-correo-sns.png` — correo de notificación recibido

## IE2 Despliegue orquestado en la nube
- [ ] `ie2-pipeline-verde.png` — ejecución completa con `deploy-eks`
- [ ] `ie2-pods.png` — `kubectl -n sanosysalvos get pods` con 2/2
- [ ] `ie2-kiali-grafo.png` — grafo ingress → servicio → postgres con candados mTLS
- [ ] `ie2-jaeger.png` — traza de una solicitud

## IE3 Dashboards y métricas
- [ ] `ie3-dashboard.png` — dashboard `sanosysalvos-devops` con datos (al menos 3 despliegues)
- [ ] `ie3-resumen-pipeline.png` — resumen del job con duración, tasa de error y enlace

## IE5 Políticas de cumplimiento
- [ ] `ie5-ruleset.png` — ruleset activo en GitHub
- [ ] `ie5-sonar.png` — quality gate en un Pull Request
- [ ] `ie5-auditoria.png` — informe con los 13 controles aprobados
- [ ] `ie5-gitleaks.png` — job de secretos aprobado

## IE6 Detención ante fallas críticas
- [ ] `ie6-falla-pruebas.png` — PR con una prueba rota: etapas omitidas y merge bloqueado
- [ ] `ie6-falla-dependencia.png` — Snyk bloquea una dependencia vulnerable
- [ ] `ie6-falla-secreto.png` — gitleaks bloquea un secreto falso
- [ ] `ie6-falla-politica.png` — la auditoría bloquea un manifiesto inseguro
- [ ] `ie6-rollback.png` — ejecución con `simulate_failure` y rollback
- [ ] `ie6-issue.png` — issue abierto automáticamente
