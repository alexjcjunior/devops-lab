import os
from pathlib import Path
import shutil
import subprocess
import sys

destination = Path(sys.argv[1])
files = subprocess.check_output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"])
for raw in set(files.split(b"\0")) - {b""}:
    path = Path(os.fsdecode(raw))
    name = path.name.lower()
    forbidden = (
        ".terraform" in path.parts or ".kube" in path.parts or ".aws" in path.parts
        or "ci-out" in path.parts or ".ci-cache" in path.parts or "backups" in path.parts
        or ".tfstate" in name or ".tfplan" in name or name.endswith((".tfvars", ".tfvars.json", ".plan", ".pem", ".key"))
        or name == ".env" or name.startswith(".env.")
        or name in {"credentials", "kubeconfig", "kubeconfig.yaml"}
    )
    if forbidden or path.is_symlink() or any(parent.is_symlink() for parent in path.parents):
        raise SystemExit(f"Sensitive path or symlink in Git-visible files: {path}")
    if not path.is_file():
        raise SystemExit(f"Git-visible path is missing or is not a regular file: {path}")
    target = destination / path
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(path, target)
