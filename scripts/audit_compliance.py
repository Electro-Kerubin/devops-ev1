#!/usr/bin/env python3
"""Auditoría automatizada de cumplimiento del repositorio y de sus manifiestos.

Uso: audit_compliance.py MANIFIESTOS_RENDERIZADOS.yaml   (lo invoca audit-compliance.sh)
Genera audit-report.md y termina con código 1 si cualquier control no se cumple.

El control de protección de ramas consulta la API de GitHub: usa las variables
GITHUB_REPOSITORY y GITHUB_TOKEN y se omite cuando se ejecuta fuera de GitHub.
"""
import datetime
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
PROTECTED_BRANCHES = ("main", "develop")
SECRET_NAME = re.compile(r"password|secret|token|api[-_]?key|private[-_]?key", re.IGNORECASE)
results = []  # (código, control, estado: True | False | None=omitido, detalle)


def record(code, control, problems, ok_detail="conforme"):
    results.append((code, control, not problems, "; ".join(problems) or ok_detail))


def read(relative):
    return (ROOT / relative).read_text(encoding="utf-8")


def workloads(manifests):
    for doc in manifests:
        if doc.get("kind") in ("Deployment", "StatefulSet", "DaemonSet", "Job"):
            yield doc, doc["spec"]["template"]["spec"]


def containers(pod):
    return pod.get("initContainers", []) + pod.get("containers", [])


def has_fixed_version(image):
    if "@sha256:" in image:
        return True
    last = image.rsplit("/", 1)[-1]
    return ":" in last and not last.endswith(":latest")


def check_images(manifests):
    problems = [f"{doc['metadata']['name']}/{c['name']}: imagen sin versión fija ({c['image']})"
                for doc, pod in workloads(manifests) for c in containers(pod)
                if not has_fixed_version(c["image"])]
    stages = set()
    for line in read("Dockerfile").splitlines():
        match = re.match(r"\s*FROM\s+(\S+)(?:\s+AS\s+(\S+))?", line, re.IGNORECASE)
        if match:
            image, alias = match.groups()
            if image not in stages and not has_fixed_version(image):
                problems.append(f"Dockerfile: imagen base sin versión fija ({image})")
            stages.add(alias)
    for name, service in yaml.safe_load(read("docker-compose.yml"))["services"].items():
        image = service.get("image", "")
        if image and "$" not in image and not has_fixed_version(image):
            problems.append(f"docker-compose.yml/{name}: imagen sin versión fija ({image})")
    record("C01", "Imágenes con versión fija (sin latest)", problems)


def check_resources(manifests):
    problems = []
    for doc, pod in workloads(manifests):
        for c in containers(pod):
            resources = c.get("resources", {})
            for kind in ("requests", "limits"):
                missing = {"cpu", "memory"} - set(resources.get(kind, {}))
                if missing:
                    problems.append(f"{doc['metadata']['name']}/{c['name']}: faltan {kind} de {', '.join(sorted(missing))}")
    record("C02", "Requests y limits de CPU y memoria", problems)


def check_security_context(manifests):
    problems = []
    for doc, pod in workloads(manifests):
        name = doc["metadata"]["name"]
        if any(pod.get(flag) for flag in ("hostNetwork", "hostPID", "hostIPC")):
            problems.append(f"{name}: comparte espacios de nombres del nodo")
        for c in containers(pod):
            context = c.get("securityContext", {})
            non_root = context.get("runAsNonRoot", pod.get("securityContext", {}).get("runAsNonRoot"))
            if non_root is not True:
                problems.append(f"{name}/{c['name']}: puede ejecutarse como root")
            if context.get("privileged"):
                problems.append(f"{name}/{c['name']}: contenedor privilegiado")
            if context.get("allowPrivilegeEscalation") is not False:
                problems.append(f"{name}/{c['name']}: permite escalar privilegios")
            if "ALL" not in context.get("capabilities", {}).get("drop", []):
                problems.append(f"{name}/{c['name']}: no elimina todas las capabilities")
    record("C03", "Contenedores sin privilegios", problems)


def check_probes(manifests):
    problems = [f"{doc['metadata']['name']}/{c['name']}: falta {probe}"
                for doc, pod in workloads(manifests) for c in pod.get("containers", [])
                for probe in ("readinessProbe", "livenessProbe") if probe not in c]
    record("C04", "Sondas de disponibilidad (readiness y liveness)", problems)


def check_manifest_secrets(manifests):
    problems = []
    for doc in manifests:
        name = doc["metadata"]["name"]
        if doc.get("kind") == "Secret":
            problems.append(f"Secret {name} versionado en el repositorio")
        if doc.get("kind") == "ConfigMap":
            problems += [f"ConfigMap {name}: la clave {key} parece un secreto"
                         for key in doc.get("data", {}) if SECRET_NAME.search(key)]
    for doc, pod in workloads(manifests):
        problems += [f"{doc['metadata']['name']}/{c['name']}: {e['name']} con valor literal"
                     for c in containers(pod) for e in c.get("env", [])
                     if SECRET_NAME.search(e["name"]) and "value" in e]
    record("C05", "Sin secretos en los manifiestos de Kubernetes", problems)


def check_application_properties():
    problems = []
    for number, line in enumerate(read("src/main/resources/application.properties").splitlines(), 1):
        key, separator, value = line.strip().partition("=")
        if separator and not key.startswith("#") and re.search(r"secret|token|api[-_]?key", key, re.IGNORECASE):
            if not re.fullmatch(r"\$\{[A-Z0-9_]+\}", value.strip()):
                problems.append(f"línea {number}: {key} debe venir solo de una variable de entorno")
    record("C06", "Secretos de la aplicación sin valores por defecto", problems)


def check_dockerfile_user():
    final_stage = re.split(r"(?im)^\s*FROM\s+", read("Dockerfile"))[-1]
    users = re.findall(r"(?im)^\s*USER\s+(\S+)", final_stage)
    problems = []
    if not users or users[-1].split(":")[0] in ("root", "0"):
        problems.append("la imagen final se ejecuta como root")
    record("C07", "Imagen final con usuario sin privilegios", problems)


def check_snyk_exceptions():
    policy = yaml.safe_load(read(".snyk")) or {}
    now = datetime.datetime.now(datetime.timezone.utc)
    problems, total = [], 0
    for issue, entries in (policy.get("ignore") or {}).items():
        for entry in entries:
            for rule in entry.values():
                total += 1
                expires = rule.get("expires")
                if isinstance(expires, str):
                    expires = datetime.datetime.fromisoformat(expires.replace("Z", "+00:00"))
                if not str(rule.get("reason", "")).strip():
                    problems.append(f"{issue}: excepción sin justificación")
                if expires is None:
                    problems.append(f"{issue}: excepción sin fecha de vencimiento")
                elif expires.replace(tzinfo=expires.tzinfo or datetime.timezone.utc) <= now:
                    problems.append(f"{issue}: excepción vencida el {expires:%Y-%m-%d}")
    record("C08", "Excepciones de seguridad justificadas y vigentes", problems, f"{total} excepción(es) vigente(s)")


def workflow_files():
    return sorted((ROOT / ".github" / "workflows").glob("*.y*ml"))


def check_workflows():
    problems = []
    for path in workflow_files():
        workflow = yaml.safe_load(path.read_text(encoding="utf-8"))
        if "permissions" not in workflow:
            problems.append(f"{path.name}: no declara permisos mínimos")
        for job_id, job in workflow["jobs"].items():
            for step in job.get("steps", []):
                action = step.get("uses", "")
                if not action or action.startswith(("./", "docker://")):
                    continue
                reference = action.partition("@")[2]
                if reference in ("", "main", "master", "latest"):
                    problems.append(f"{path.name}/{job_id}: acción sin versión fija ({action})")
    record("C09", "Workflows con permisos mínimos y acciones versionadas", problems)


def check_dependabot():
    path = ROOT / ".github" / "dependabot.yml"
    problems = [] if path.exists() and yaml.safe_load(path.read_text(encoding="utf-8")).get("updates") else \
        ["falta .github/dependabot.yml"]
    record("C10", "Actualización automática de dependencias (Dependabot)", problems)


def check_zero_trust(manifests):
    problems = []
    namespaces = [d for d in manifests if d.get("kind") == "Namespace"]
    if not any(n["metadata"].get("labels", {}).get("pod-security.kubernetes.io/enforce") == "restricted"
               for n in namespaces):
        problems.append("el namespace no exige Pod Security 'restricted'")
    if not any(d.get("kind") == "PeerAuthentication" and d["spec"].get("mtls", {}).get("mode") == "STRICT"
               for d in manifests):
        problems.append("no hay mTLS estricto (PeerAuthentication STRICT)")
    record("C11", "Namespace restringido y mTLS estricto", problems)


def ruleset_checks():
    ruleset = json.loads(read(".github/rulesets/main-develop.json"))
    for rule in ruleset["rules"]:
        if rule["type"] == "required_status_checks":
            return [c["context"] for c in rule["parameters"]["required_status_checks"]]
    return []


def check_ruleset_matches_pipeline():
    names = {job.get("name", job_id) for path in workflow_files()
             for job_id, job in yaml.safe_load(path.read_text(encoding="utf-8"))["jobs"].items()}
    problems = [f"check requerido sin job en el pipeline: {c}" for c in ruleset_checks() if c not in names]
    record("C12", "Checks obligatorios del ruleset coinciden con el pipeline", problems)


def check_branch_protection():
    control = "Protección de ramas activa en main y develop"
    repository, token = os.getenv("GITHUB_REPOSITORY"), os.getenv("GITHUB_TOKEN")
    if not repository or not token:
        results.append(("C13", control, None, "omitido: requiere GITHUB_REPOSITORY y GITHUB_TOKEN"))
        return
    expected = set(ruleset_checks())
    problems = []
    for branch in PROTECTED_BRANCHES:
        request = urllib.request.Request(
            f"https://api.github.com/repos/{repository}/rules/branches/{branch}",
            headers={"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json",
                     "User-Agent": "compliance-audit"})
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                rules = json.load(response)
        except urllib.error.URLError as error:
            problems.append(f"{branch}: no se pudo consultar la API ({error})")
            continue
        types = {r["type"] for r in rules}
        missing = {"pull_request", "required_status_checks", "non_fast_forward", "deletion"} - types
        if missing:
            problems.append(f"{branch}: faltan las reglas {', '.join(sorted(missing))}")
        approvals = max((r["parameters"].get("required_approving_review_count", 0)
                         for r in rules if r["type"] == "pull_request"), default=0)
        if "pull_request" in types and approvals < 1:
            problems.append(f"{branch}: no exige aprobación en los Pull Requests")
        required = {c["context"] for r in rules if r["type"] == "required_status_checks"
                    for c in r["parameters"]["required_status_checks"]}
        if "required_status_checks" in types and expected - required:
            problems.append(f"{branch}: checks no exigidos: {', '.join(sorted(expected - required))}")
    record("C13", control, problems)


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    manifests = [d for d in yaml.safe_load_all(Path(sys.argv[1]).read_text(encoding="utf-8")) if d]
    check_images(manifests)
    check_resources(manifests)
    check_security_context(manifests)
    check_probes(manifests)
    check_manifest_secrets(manifests)
    check_application_properties()
    check_dockerfile_user()
    check_snyk_exceptions()
    check_workflows()
    check_dependabot()
    check_zero_trust(manifests)
    check_ruleset_matches_pipeline()
    check_branch_protection()

    failed = sum(1 for r in results if r[2] is False)
    icons = {True: "✅ Cumple", False: "❌ No cumple", None: "⚪ Omitido"}
    lines = [
        "## Auditoría de cumplimiento",
        "",
        f"Fecha: {datetime.datetime.now(datetime.timezone.utc):%Y-%m-%d %H:%M} UTC · "
        f"Commit: {os.getenv('GITHUB_SHA', 'local')[:7]}",
        "",
        "| Código | Control | Resultado | Detalle |",
        "|---|---|---|---|",
        *[f"| {code} | {control} | {icons[ok]} | {detail} |" for code, control, ok, detail in results],
        "",
        f"**Resultado: {'RECHAZADO' if failed else 'APROBADO'}** ({failed} control(es) incumplido(s))",
    ]
    report = "\n".join(lines) + "\n"
    print(report)
    (ROOT / "audit-report.md").write_text(report, encoding="utf-8")
    if os.getenv("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as summary:
            summary.write(report)
    for code, control, ok, detail in results:
        if ok is False and os.getenv("GITHUB_ACTIONS"):
            print(f"::error title={code} {control}::{detail}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
