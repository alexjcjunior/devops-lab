from uuid import uuid4

import pytest
from botocore.exceptions import EndpointConnectionError
from fastapi.testclient import TestClient

from reports.api import create_app
from reports.backend import MAX_UPLOAD, Conflict, local_endpoint


class Backend:
    def submit(self, report_id, filename, body):
        return {"report_id": report_id, "filename": filename, "size": len(body), "status": "queued"}


def test_valid_upload_and_metrics():
    report_id = str(uuid4())
    with TestClient(create_app(Backend())) as client:
        response = client.post("/reports?filename=report.csv", content=b"a,b\n",
                               headers={"Idempotency-Key": report_id})
        assert response.status_code == 202
        assert response.json()["report_id"] == report_id
        assert 'route="/reports"' in client.get("/metrics").text


@pytest.mark.parametrize("path,body,headers,status", [
    ("/reports?filename=../bad", b"data", {}, 422),
    ("/reports?filename=good", b"", {}, 400),
    ("/reports?filename=good", b"x", {"Content-Length": str(MAX_UPLOAD + 1)}, 413),
    ("/reports?filename=good", b"x", {"Idempotency-Key": "invalid"}, 422),
])
def test_invalid_upload(path, body, headers, status):
    with TestClient(create_app(Backend())) as client:
        assert client.post(path, content=body, headers=headers).status_code == status


def test_chunked_upload_is_limited():
    def chunks():
        for _ in range(11):
            yield b"x" * (1024 * 1024)

    with TestClient(create_app(Backend())) as client:
        assert client.post("/reports?filename=large", content=chunks()).status_code == 413


def test_dependency_failure_and_conflict():
    class Unavailable(Backend):
        def ready(self):
            raise EndpointConnectionError(endpoint_url="http://ministack:4566")

        def submit(self, *_):
            raise Conflict("conflict")

    with TestClient(create_app(Unavailable())) as client:
        assert client.get("/health/live").status_code == 200
        assert client.get("/health/ready").status_code == 503
        assert client.post("/reports?filename=report", content=b"x").status_code == 409


@pytest.mark.parametrize("endpoint", [
    "https://s3.amazonaws.com", "http://ministack:4566@elsewhere:4566",
    "http://ministack:4566/redirect", "http://ministack:4566?foo",
])
def test_reject_nonlocal_endpoint(endpoint):
    with pytest.raises(ValueError):
        local_endpoint(endpoint)
