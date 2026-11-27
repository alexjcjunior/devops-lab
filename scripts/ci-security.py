import datetime as dt
import json
from pathlib import Path
import sys

BLOCKING = {"HIGH", "CRITICAL"}


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def exceptions():
    active = {}
    today = dt.datetime.now(dt.timezone.utc).date()
    for rule in load(Path("ci/security-exceptions.json"))["exceptions"]:
        severity_report = rule["report"]
        if severity_report not in {"dependencies", "iac", "api", "worker"}:
            raise ValueError("invalid exception report")
        for field in ("id", "target", "owner", "reason", "ticket"):
            if not isinstance(rule[field], str) or not rule[field].strip():
                raise ValueError(f"missing exception field {field}")
        key = (severity_report, rule["target"], rule["id"])
        expiry = dt.date.fromisoformat(rule["expires_on"])
        if key in active:
            raise ValueError(f"duplicate exception {key}")
        if expiry >= today:
            active[key] = rule
    return active


def scan_json(path):
    report = load(path)
    if report.get("SchemaVersion") != 2:
        raise ValueError(f"invalid Trivy report: {path}")
    return report.get("Results") or []


def secrets(raw, safe):
    findings = [
        {"target": result["Target"], "rule": match["RuleID"], "severity": match["Severity"],
         "start_line": match.get("StartLine"), "end_line": match.get("EndLine")}
        for result in scan_json(raw) for match in result.get("Secrets") or []
    ]
    safe.write_text(json.dumps(findings, indent=2) + "\n", encoding="utf-8")
    if findings:
        print(f"Blocked: {len(findings)} potential secrets; see redacted report.")
    return bool(findings)


def enforce(directory):
    rules = exceptions()
    blocked = 0
    for name in ("dependencies", "iac", "api", "worker"):
        counts = {}
        for result in scan_json(directory / f"{name}.json"):
            target = result["Target"]
            for field, key in (("Vulnerabilities", "VulnerabilityID"), ("Misconfigurations", "ID")):
                for finding in result.get(field) or []:
                    severity = finding["Severity"]
                    counts[severity] = counts.get(severity, 0) + 1
                    if severity not in BLOCKING:
                        continue
                    rule = rules.get((name, target, finding[key]))
                    if rule:
                        print(f"Exception {finding[key]} {rule['ticket']} until {rule['expires_on']}")
                    else:
                        blocked += 1
                        print(f"BLOCK {name} {severity} {finding[key]} {target} {finding.get('PkgName', '')}")
        print(f"{name}: {json.dumps(counts, sort_keys=True)}")
    for component in ("api", "worker"):
        bom = load(directory / f"{component}.cdx.json")
        if bom.get("bomFormat") != "CycloneDX" or not bom.get("components"):
            raise ValueError(f"missing or invalid SBOM: {component}")
    print(f"Blocking findings: {blocked}")
    return bool(blocked)


if __name__ == "__main__":
    if sys.argv[1] == "secrets":
        sys.exit(secrets(Path(sys.argv[2]), Path(sys.argv[3])))
    sys.exit(enforce(Path(sys.argv[2])))
