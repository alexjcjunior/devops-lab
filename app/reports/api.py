import asyncio
import logging
import re
from uuid import UUID, uuid4

from botocore.exceptions import BotoCoreError, ClientError
from fastapi import FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import JSONResponse, Response
from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, Counter, Histogram, generate_latest
from starlette.concurrency import run_in_threadpool

from .backend import MAX_UPLOAD, Backend, Conflict, IntegrityError, Missing, event

UPSTREAM_ERRORS = (BotoCoreError, ClientError, IntegrityError)
FILENAME = r"^[A-Za-z0-9][A-Za-z0-9._-]{0,119}$"
PUBLIC_FIELDS = {"report_id", "filename", "size", "sha256", "status", "attempts", "created_at",
                 "processed_at", "failure"}


def public(item):
    return {name: value for name, value in item.items() if name in PUBLIC_FIELDS}


async def body_bytes(request):
    size = request.headers.get("content-length")
    if size is not None:
        if not size.isascii() or not size.isdecimal() or len(size) > 10:
            raise HTTPException(400, "invalid Content-Length")
        if int(size) > MAX_UPLOAD:
            raise HTTPException(413, "upload exceeds 10 MiB")
    buffer = bytearray()
    async with asyncio.timeout(15):
        async for chunk in request.stream():
            if len(buffer) + len(chunk) > MAX_UPLOAD:
                raise HTTPException(413, "upload exceeds 10 MiB")
            buffer.extend(chunk)
    if not buffer:
        raise HTTPException(400, "report must not be empty")
    return bytes(buffer)


def create_app(backend=None):
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    backend = backend if backend is not None else Backend()
    app = FastAPI(title="DevOps Lab Reports", version="1.0.0")
    registry = CollectorRegistry()
    requests = Counter("reports_http_requests_total", "HTTP requests", ("method", "route", "status"),
                       registry=registry)
    duration = Histogram("reports_http_request_seconds", "HTTP request time", ("route",), registry=registry)

    @app.middleware("http")
    async def observe(request, call_next):
        loop = asyncio.get_running_loop()
        started = loop.time()
        response = await call_next(request)
        route = getattr(request.scope.get("route"), "path", "unmatched")
        method = request.method if request.method in {"GET", "POST", "HEAD", "OPTIONS"} else "OTHER"
        requests.labels(method, route, response.status_code).inc()
        duration.labels(route).observe(loop.time() - started)
        return response

    @app.exception_handler(Missing)
    async def not_found(_, exc):
        return JSONResponse({"detail": "report not found"}, status_code=404)

    async def unavailable(_, exc):
        event("upstream_unavailable", error=type(exc).__name__)
        return JSONResponse({"detail": "storage or queue unavailable"}, status_code=503)

    for error in UPSTREAM_ERRORS:
        app.add_exception_handler(error, unavailable)

    @app.get("/health/live")
    def live():
        return {"status": "live"}

    @app.get("/health/ready")
    def ready():
        backend.ready()
        return {"status": "ready"}

    @app.get("/metrics", include_in_schema=False)
    def metrics():
        return Response(generate_latest(registry), headers={"Content-Type": CONTENT_TYPE_LATEST})

    @app.post("/reports", status_code=202)
    async def upload(
        request: Request,
        filename: str = Query(pattern=FILENAME),
        idempotency_key: UUID | None = Header(default=None),
    ):
        report_id = str(idempotency_key or uuid4())
        try:
            body = await body_bytes(request)
        except TimeoutError as exc:
            raise HTTPException(408, "upload timed out") from exc
        try:
            item = await run_in_threadpool(backend.submit, report_id, filename, body)
        except Conflict as exc:
            raise HTTPException(409, str(exc)) from exc
        except UPSTREAM_ERRORS as exc:
            event("upload_incomplete", report_id=report_id, error=type(exc).__name__)
            raise HTTPException(503, {"report_id": report_id, "message": "retry with same key"}) from exc
        event("upload_accepted", report_id=report_id, status=item["status"])
        return public(item)

    @app.get("/reports")
    def list_reports(limit: int = Query(25, ge=1, le=100),
                     after: str | None = Query(None, max_length=128, pattern=r"^[A-Za-z0-9-]+$")):
        items, cursor = backend.list(limit, after)
        return {"items": [public(item) for item in items], "next": cursor}

    @app.get("/reports/{report_id}")
    def status(report_id: UUID):
        return public(backend.get(str(report_id)))

    @app.get("/reports/{report_id}/download")
    def download(report_id: UUID):
        item = backend.get(str(report_id))
        if "object_version" not in item:
            raise HTTPException(409, "upload has not been persisted")
        if not re.fullmatch(FILENAME, item["filename"]):
            raise IntegrityError("unsafe filename in stored metadata")
        return Response(backend.read_object(item), media_type="application/octet-stream",
                        headers={"Content-Disposition": f'attachment; filename="{item["filename"]}"'})

    return app
