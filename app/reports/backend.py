import hashlib
import json
import logging
import os
import time
from urllib.parse import urlsplit
from uuid import uuid4

import boto3
from boto3.dynamodb.types import TypeDeserializer, TypeSerializer
from botocore.config import Config
from botocore.exceptions import ClientError

MAX_UPLOAD = 10 * 1024 * 1024
MAX_ATTEMPTS = 3
LEASE_SECONDS = 60
TERMINAL = {"complete", "failed"}
SERIALIZER = TypeSerializer()
DESERIALIZER = TypeDeserializer()
LOG = logging.getLogger("reports")


class Conflict(Exception):
    pass


class Missing(Exception):
    pass


class IntegrityError(Exception):
    pass


def event(name, **fields):
    LOG.info(json.dumps({"event": name, **fields}, separators=(",", ":")))


def local_endpoint(endpoint):
    parsed = urlsplit(endpoint)
    if (
        parsed.scheme != "http"
        or parsed.hostname not in {"ministack", "127.0.0.1", "localhost"}
        or parsed.port != 4566
        or parsed.netloc != f"{parsed.hostname}:4566"
        or parsed.path not in {"", "/"}
        or parsed.query
        or parsed.fragment
    ):
        raise ValueError("MiniStack endpoint must be explicitly local")
    return endpoint.rstrip("/")


def encode(values):
    return {name: SERIALIZER.serialize(value) for name, value in values.items()}


def decode(values):
    return {name: DESERIALIZER.deserialize(value) for name, value in values.items()}


def code(exc):
    return exc.response["Error"]["Code"]


class Backend:
    def __init__(self):
        self.endpoint = local_endpoint(os.getenv("REPORTS_AWS_ENDPOINT", "http://ministack:4566"))
        self.bucket = os.getenv("REPORTS_BUCKET", "devops-lab-relatorios")
        self.table = os.getenv("REPORTS_TABLE", "devops-lab-relatorios-indice")
        self.queue = os.getenv("REPORTS_QUEUE", "devops-lab-relatorios-fila")
        config = Config(
            connect_timeout=2,
            read_timeout=6,
            retries={"total_max_attempts": 2, "mode": "standard"},
            s3={"addressing_style": "path"},
            proxies={},
        )
        access_key = os.getenv("AWS_ACCESS_KEY_ID", "test")
        secret_key = os.getenv("AWS_SECRET_ACCESS_KEY", "test")
        if (access_key, secret_key) != ("test", "test"):
            raise ValueError("Only fictitious lab credentials are allowed")
        session = boto3.session.Session(
            aws_access_key_id=access_key, aws_secret_access_key=secret_key, region_name="us-east-1"
        )
        self.s3, self.sqs, self.ddb = (
            session.client(service, endpoint_url=self.endpoint, config=config)
            for service in ("s3", "sqs", "dynamodb")
        )

    def queue_url(self):
        path = urlsplit(self.sqs.get_queue_url(QueueName=self.queue)["QueueUrl"]).path
        if path != f"/000000000000/{self.queue}":
            raise IntegrityError("unexpected MiniStack queue path")
        return self.endpoint + path

    def ready(self):
        self.s3.head_bucket(Bucket=self.bucket)
        table = self.ddb.describe_table(TableName=self.table)["Table"]
        if table["TableStatus"] != "ACTIVE":
            raise IntegrityError("DynamoDB table is not active")
        self.sqs.get_queue_attributes(QueueUrl=self.queue_url(), AttributeNames=["QueueArn"])

    def get(self, report_id):
        result = self.ddb.get_item(
            TableName=self.table, Key=encode({"report_id": report_id}), ConsistentRead=True
        )
        item = decode(result.get("Item", {}))
        if item.get("kind") != "report":
            raise Missing(report_id)
        return item

    def list(self, limit, after):
        options = {}
        if after is not None:
            options["ExclusiveStartKey"] = encode({"report_id": after})
        page = self.ddb.scan(
            TableName=self.table,
            Limit=limit,
            FilterExpression="kind = :kind",
            ExpressionAttributeValues=encode({":kind": "report"}),
            **options,
        )
        cursor = decode(page.get("LastEvaluatedKey", {})).get("report_id")
        return [decode(item) for item in page["Items"]], cursor

    def update(self, report_id, expression, condition, values):
        try:
            result = self.ddb.update_item(
                TableName=self.table,
                Key=encode({"report_id": report_id}),
                UpdateExpression=expression,
                ConditionExpression=condition,
                ExpressionAttributeNames={"#s": "status"},
                ExpressionAttributeValues=encode(values),
                ReturnValues="ALL_NEW",
            )
        except ClientError as exc:
            if code(exc) == "ConditionalCheckFailedException":
                return None
            raise
        return decode(result["Attributes"])

    def reserve(self, report_id, filename, body):
        item = {
            "report_id": report_id,
            "kind": "report",
            "filename": filename,
            "size": len(body),
            "sha256": hashlib.sha256(body).hexdigest(),
            "status": "uploading",
            "attempts": 0,
            "lease_until": 0,
            "created_at": int(time.time()),
        }
        try:
            self.ddb.put_item(
                TableName=self.table, Item=encode(item),
                ConditionExpression="attribute_not_exists(report_id)",
            )
        except ClientError as exc:
            if code(exc) != "ConditionalCheckFailedException":
                raise
            existing = self.get(report_id)
            if (existing["sha256"], existing["filename"]) != (item["sha256"], filename):
                raise Conflict("idempotency key already used with different content") from exc
            return existing
        return item

    @staticmethod
    def key(report_id):
        return f"reports/{report_id}"

    def persist(self, report_id, body, sha256):
        key = self.key(report_id)
        try:
            result = self.s3.put_object(
                Bucket=self.bucket, Key=key, Body=body, Metadata={"sha256": sha256},
                ContentType="application/octet-stream", IfNoneMatch="*",
            )
        except ClientError as exc:
            if code(exc) not in {"PreconditionFailed", "412"}:
                raise
            result = self.s3.head_object(Bucket=self.bucket, Key=key)
            if result.get("Metadata", {}).get("sha256") != sha256:
                raise IntegrityError("stored object checksum metadata does not match") from exc
        version = result.get("VersionId")
        if not version or version == "null":
            raise IntegrityError("S3 bucket versioning must be enabled")
        return version

    def submit(self, report_id, filename, body):
        item = self.reserve(report_id, filename, body)
        if item["status"] == "uploading":
            version = self.persist(report_id, body, item["sha256"])
            item = self.update(
                report_id, "SET #s = :queued, object_version = :version", "#s = :uploading",
                {":queued": "queued", ":version": version, ":uploading": "uploading"},
            ) or self.get(report_id)
        if item["status"] == "queued":
            self.sqs.send_message(
                QueueUrl=self.queue_url(), MessageBody=json.dumps({"report_id": report_id})
            )
        return item

    def read_object(self, item):
        response = self.s3.get_object(
            Bucket=self.bucket, Key=self.key(item["report_id"]), VersionId=item["object_version"]
        )
        stream = response["Body"]
        try:
            body = stream.read(MAX_UPLOAD + 1)
        finally:
            stream.close()
        if len(body) != item["size"] or hashlib.sha256(body).hexdigest() != item["sha256"]:
            raise IntegrityError("stored report size or SHA-256 differs")
        return body

    def claim(self, report_id):
        now = int(time.time())
        return self.update(
            report_id,
            "SET #s = :processing, lease_until = :until, lease_token = :token, attempts = attempts + :one",
            "(#s = :queued OR (#s = :processing AND lease_until <= :now)) AND attempts < :max",
            {":queued": "queued", ":processing": "processing", ":until": now + LEASE_SECONDS,
             ":token": str(uuid4()), ":one": 1, ":now": now, ":max": MAX_ATTEMPTS},
        )

    def finish(self, item, status, error=""):
        return self.update(
            item["report_id"],
            "SET #s = :status, processed_at = :now, failure = :error, lease_until = :zero",
            "#s = :processing AND lease_token = :token",
            {":status": status, ":now": int(time.time()), ":error": error, ":zero": 0,
             ":processing": "processing", ":token": item["lease_token"]},
        )

    def fail_expired(self, report_id):
        return self.update(
            report_id,
            "SET #s = :failed, failure = :error, processed_at = :now",
            "#s = :processing AND lease_until <= :now AND attempts >= :max",
            {":failed": "failed", ":error": "retry_limit", ":now": int(time.time()),
             ":processing": "processing", ":max": MAX_ATTEMPTS},
        )
