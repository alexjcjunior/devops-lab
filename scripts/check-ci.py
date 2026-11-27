"""Offline structural checks. GitLab CI Lint remains the server-side authority."""
from pathlib import Path

import yaml

config = yaml.safe_load(Path(".gitlab-ci.yml").read_text(encoding="utf-8"))
assert config["stages"] == ["validate", "test", "build", "security", "publish"]
jobs = {
    "validate": "validate", "unit": "test", "integration": "test",
    "build_api": "build", "build_worker": "build", "security": "security", "publish": "publish",
}
resolved = {
    name: {**config.get(config[name].get("extends"), {}), **config[name]}
    for name in jobs
}
assert {name: job["stage"] for name, job in resolved.items()} == jobs

def needs(job):
    return {item if isinstance(item, str) else item["job"] for item in job.get("needs", [])}

assert "needs" not in resolved["unit"] and "needs" not in resolved["integration"]
for name in ("build_api", "build_worker"):
    assert needs(resolved[name]) == {"unit", "integration"}
assert needs(resolved["security"]) == {"build_api", "build_worker"}
assert needs(resolved["publish"]) == {"build_api", "build_worker", "security"}
for job in resolved.values():
    assert not job.get("allow_failure", False)
    artifacts = job.get("artifacts", {})
    assert not artifacts.get("untracked", False)
    assert all(
        path.startswith("ci-out/") and "." in path.rsplit("/", 1)[-1]
        for path in artifacts.get("paths", [])
    )
manual, disabled = resolved["publish"]["rules"]
assert manual["when"] == "manual" and manual["allow_failure"] is False
assert "$CI_DEFAULT_BRANCH" in manual["if"] and '$CI_COMMIT_REF_PROTECTED == "true"' in manual["if"]
assert '$ENABLE_REGISTRY_PUBLISH == "true"' in manual["if"] and disabled["when"] == "never"
assert config["workflow"]["rules"][-1] == {"when": "never"}
print("YAML, stages, mandatory gates, publication rule and artifact allowlist: OK")
