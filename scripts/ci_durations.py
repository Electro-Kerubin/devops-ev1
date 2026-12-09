#!/usr/bin/env python3
"""Calcula las duraciones del CI a partir de la respuesta de la API de GitHub Actions (jobs de una ejecución).

Entrada (stdin): JSON de GET /repos/{repo}/actions/runs/{id}/jobs
Salida (stdout): "<segundos de build> <segundos de pruebas> <segundos de CI>" o nada si faltan datos.
  - build: job "Construir imagen Docker" (incluye las pruebas de la etapa test del Dockerfile)
  - pruebas: job "Pruebas unitarias y cobertura (JaCoCo)"
  - CI: desde el inicio del primer job hasta el fin del último job previo al despliegue
"""
import json
import sys
from datetime import datetime

BUILD = "Construir imagen Docker"
TESTS = "Pruebas unitarias y cobertura (JaCoCo)"
CI_JOBS = {"Snyk - dependencias (SCA)", TESTS, "SonarCloud - calidad y seguridad (SAST)", "Validar manifiestos de Kubernetes",
           "Escaneo de secretos (gitleaks)", "Auditoría de cumplimiento", BUILD, "Escanear imagen (Snyk Container)",
           "Publicar imagen en DockerHub"}


def parse(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00")) if value else None


def seconds(job):
    start, end = parse(job.get("started_at")), parse(job.get("completed_at"))
    return int((end - start).total_seconds()) if start and end else None


def main():
    jobs = {j["name"]: j for j in json.load(sys.stdin).get("jobs", []) if j.get("conclusion") == "success"}
    build, tests = jobs.get(BUILD), jobs.get(TESTS)
    ci = [j for name, j in jobs.items() if name in CI_JOBS]
    if not (build and tests and ci):
        return
    starts = [parse(j["started_at"]) for j in ci]
    ends = [parse(j["completed_at"]) for j in ci]
    print(seconds(build), seconds(tests), int((max(ends) - min(starts)).total_seconds()))


if __name__ == "__main__":
    main()
