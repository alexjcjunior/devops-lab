import json
import logging
import signal
from threading import Event
from time import time
from uuid import UUID

from botocore.exceptions import BotoCoreError, ClientError

from .backend import LEASE_SECONDS, MAX_ATTEMPTS, TERMINAL, Backend, IntegrityError, Missing, event

OPERATION_ERRORS = (BotoCoreError, ClientError, IntegrityError, OSError)


def handle(backend, queue_url, message):
    receipt = message["ReceiptHandle"]

    def ack():
        backend.sqs.delete_message(QueueUrl=queue_url, ReceiptHandle=receipt)

    try:
        report_id = str(UUID(json.loads(message["Body"])["report_id"]))
    except (ValueError, TypeError, KeyError, AttributeError):
        event("invalid_message")
        ack()
        return

    try:
        item = backend.get(report_id)
    except Missing:
        event("report_missing", report_id=report_id)
        ack()
        return

    if item["status"] in TERMINAL:
        ack()
        return
    if item["status"] == "processing" and item["lease_until"] <= int(time()):
        if item["attempts"] >= MAX_ATTEMPTS:
            if backend.fail_expired(report_id):
                event("retry_limit", report_id=report_id)
                ack()
            return

    item = backend.claim(report_id)
    if item is None:
        return
    attempt = int(item["attempts"])
    try:
        backend.read_object(item)
    except OPERATION_ERRORS as exc:
        status = "failed" if attempt >= MAX_ATTEMPTS else "queued"
        if backend.finish(item, status, type(exc).__name__):
            event("processing_error", report_id=report_id, status=status, attempt=attempt)
            if status == "failed":
                ack()
            else:
                backend.sqs.change_message_visibility(
                    QueueUrl=queue_url, ReceiptHandle=receipt, VisibilityTimeout=2 ** attempt
                )
        return

    if backend.finish(item, "complete"):
        event("processing_complete", report_id=report_id, attempt=attempt)
        ack()


def main():
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    stop = Event()
    for name in (signal.SIGINT, signal.SIGTERM):
        signal.signal(name, lambda *_: stop.set())
    backend = Backend()
    backoff = 1
    event("worker_started")
    while not stop.is_set():
        try:
            queue_url = backend.queue_url()
            result = backend.sqs.receive_message(
                QueueUrl=queue_url, MaxNumberOfMessages=1, WaitTimeSeconds=2,
                VisibilityTimeout=LEASE_SECONDS + 5,
            )
            for message in result.get("Messages", []):
                handle(backend, queue_url, message)
            backoff = 1
        except OPERATION_ERRORS as exc:
            event("worker_dependency_error", error=type(exc).__name__, retry_seconds=backoff)
            stop.wait(backoff)
            backoff = min(backoff * 2, 15)
    event("worker_stopped")


if __name__ == "__main__":
    main()
