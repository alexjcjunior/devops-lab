import json
from unittest.mock import Mock
from uuid import uuid4

import pytest

from reports.backend import IntegrityError
from reports.worker import handle


@pytest.fixture
def message():
    return {"Body": json.dumps({"report_id": str(uuid4())}), "ReceiptHandle": "receipt"}


def test_completed_delivery_only_acknowledged(message):
    backend = Mock()
    backend.get.return_value = {"status": "complete"}
    handle(backend, "queue", message)
    backend.claim.assert_not_called()
    backend.sqs.delete_message.assert_called_once()


def test_claim_and_commit_before_ack(message):
    backend = Mock()
    backend.get.return_value = {"status": "queued"}
    backend.claim.return_value = {"attempts": 1}
    handle(backend, "queue", message)
    assert [call[0] for call in backend.mock_calls] == [
        "get", "claim", "read_object", "finish", "sqs.delete_message"
    ]


def test_duplicate_cannot_steal_active_lease(message):
    backend = Mock()
    backend.get.return_value = {"status": "processing", "lease_until": 10 ** 20}
    backend.claim.return_value = None
    handle(backend, "queue", message)
    backend.read_object.assert_not_called()
    backend.sqs.delete_message.assert_not_called()


@pytest.mark.parametrize("attempt,expected", [(1, "queued"), (3, "failed")])
def test_bounded_retry(message, attempt, expected):
    backend = Mock()
    backend.get.return_value = {"status": "queued"}
    item = {"attempts": attempt}
    backend.claim.return_value = item
    backend.read_object.side_effect = IntegrityError("checksum mismatch")
    handle(backend, "queue", message)
    backend.finish.assert_called_once_with(item, expected, "IntegrityError")
    assert backend.sqs.delete_message.called == (attempt == 3)
    assert backend.sqs.change_message_visibility.called == (attempt < 3)
