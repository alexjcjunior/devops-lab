#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
export KUBECONFIG="$HOME/.kube/devops-lab-kind"
k() { kubectl --context kind-devops-lab -n reports "$@"; }
selector=app.kubernetes.io/component=api,app.kubernetes.io/instance=reports

for component in api worker; do
  k exec "deployment/reports-$component" -- python -c     'from reports.backend import Backend; Backend().ready(); print("S3, SQS e DynamoDB acessiveis")'
done

old=$(k get pod -l "$selector" -o jsonpath='{.items[0].metadata.name}')
test "$(k get deployment reports-api -o jsonpath='{.spec.replicas}')" = 1
k delete pod "$old" --wait=true --timeout=60s
for _ in {1..30}; do
  new=$(k get pod -l "$selector" -o jsonpath='{.items[0].metadata.name}')
  if [[ -n $new && $new != "$old" ]]; then break; fi
  sleep 1
done
test -n "$new"
test "$new" != "$old"
k wait --for=condition=Ready "pod/$new" --timeout=120s
echo "replacement=$old -> $new"

reset() { k scale deployment/reports-api --replicas=1; }
trap reset EXIT
k scale deployment/reports-api --replicas=2
k rollout status deployment/reports-api --timeout=120s
test "$(k get deployment reports-api -o jsonpath='{.status.readyReplicas}')" = 2
k get pods -l "$selector" -o wide

python3 - <<'PY'
import concurrent.futures
import hashlib
import json
import subprocess
import time
from urllib.request import Request, urlopen
from uuid import uuid4

base = "http://127.0.0.1:18081"
report_id = str(uuid4())
body = b"region,total\nkind,2\n"
headers = {"Content-Type": "application/octet-stream", "Idempotency-Key": report_id}

def request(path, data=None):
    with urlopen(Request(base + path, data=data, headers=headers), timeout=45) as response:
        return response.status, response.read()

assert request("/health/ready")[0] == 200
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    results = list(pool.map(lambda _: request("/reports?filename=kind.csv", body), range(2)))
assert all(code == 202 and json.loads(data)["report_id"] == report_id for code, data in results)
for _ in range(45):
    item = json.loads(request(f"/reports/{report_id}")[1])
    if item["status"] == "complete":
        break
    assert item["status"] != "failed", item
    time.sleep(0.5)
assert item["status"] == "complete" and item["attempts"] == 1, item
download = request(f"/reports/{report_id}/download")[1]
assert download == body
assert item["sha256"] == hashlib.sha256(download).hexdigest()
probe = (
    "from reports.backend import Backend; import sys; "
    "b=Backend(); result=b.s3.list_object_versions(Bucket=b.bucket, Prefix=b.key(sys.argv[1])); "
    "assert len(result.get('Versions', [])) == 1, result; print('unique_s3_version=1')"
)
subprocess.run([
    "kubectl", "--context", "kind-devops-lab", "-n", "reports", "exec",
    "deployment/reports-worker", "--", "python", "-c", probe, report_id,
], check=True)
print(json.dumps(item, sort_keys=True))
PY
reset
trap - EXIT
k rollout status deployment/reports-api --timeout=120s
