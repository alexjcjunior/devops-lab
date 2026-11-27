import hashlib
import json
import os
import time
from uuid import uuid4

import httpx
import pytest

from reports.backend import Backend, encode

pytestmark = pytest.mark.skipif(not os.getenv("REPORTS_TEST_API"), reason="isolated Compose stack required")


def poll(operation, timeout=30):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            if result := operation():
                return result
        except httpx.TransportError:
            pass
        time.sleep(0.4)
    pytest.fail(f"condition not met within {timeout}s")


def client():
    return httpx.Client(base_url=os.environ["REPORTS_TEST_API"], timeout=20)


def test_pipeline():
    backend = Backend()
    report_id = str(uuid4())
    body = b"region,total\nlocal,2\n"
    headers = {"Idempotency-Key": report_id}
    with client() as api:
        poll(lambda: api.get("/health/ready").status_code == 200)
        response = api.post("/reports?filename=report.csv", content=body, headers=headers)
        assert response.status_code == 202, response.text
        assert response.json()["report_id"] == report_id

        def completed():
            status = api.get(f"/reports/{report_id}").raise_for_status().json()
            assert status["status"] != "failed", status
            return status if status["status"] == "complete" else None

        status = poll(completed)
        assert status["attempts"] == 1
        assert status["sha256"] == hashlib.sha256(body).hexdigest()
        stored = backend.get(report_id)
        assert stored["status"] == "complete"
        assert backend.read_object(stored) == body
        listed = api.get("/reports").raise_for_status().json()["items"]
        assert any(item["report_id"] == report_id for item in listed)
        download = api.get(f"/reports/{report_id}/download").raise_for_status()
        assert download.content == body
        assert 'filename="report.csv"' in download.headers["Content-Disposition"]

        queue = backend.queue_url()
        backend.sqs.send_message(QueueUrl=queue, MessageBody=json.dumps({"report_id": report_id}))

        def drained():
            attrs = backend.sqs.get_queue_attributes(
                QueueUrl=queue, AttributeNames=["ApproximateNumberOfMessages", "ApproximateNumberOfMessagesNotVisible"]
            )["Attributes"]
            return all(int(value) == 0 for value in attrs.values())

        poll(drained)
        assert completed()["attempts"] == 1
        assert api.post("/reports?filename=report.csv", content=body, headers=headers).status_code == 202
        assert api.post("/reports?filename=report.csv", content=b"different", headers=headers).status_code == 409
        versions = backend.s3.list_object_versions(Bucket=backend.bucket, Prefix=backend.key(report_id))
        assert len(versions["Versions"]) == 1
        assert "reports_http_requests_total" in api.get("/metrics").text


def test_worker_retry_limit():
    backend = Backend()
    report_id = str(uuid4())
    backend.ddb.put_item(TableName=backend.table, Item=encode({
        "kind": "report", "report_id": report_id, "filename": "missing.csv",
        "size": 1, "sha256": "0" * 64, "status": "queued", "attempts": 0,
        "lease_until": 0, "object_version": str(uuid4()),
    }))
    backend.sqs.send_message(QueueUrl=backend.queue_url(), MessageBody=json.dumps({"report_id": report_id}))
    with client() as api:
        def failed():
            status = api.get(f"/reports/{report_id}").raise_for_status().json()
            return status if status["status"] == "failed" else None
        result = poll(failed, timeout=45)
        assert result["attempts"] == 3


def test_dependency_outage():
    with client() as api:
        assert api.get("/health/live").status_code == 200
        assert api.get("/health/ready").status_code == 503
        result = api.post("/reports?filename=outage.txt", content=b"data")
        assert result.status_code == 503
        assert result.json()["detail"]["report_id"]


def test_dependency_recovery():
    with client() as api:
        poll(lambda: api.get("/health/ready").status_code == 200)
