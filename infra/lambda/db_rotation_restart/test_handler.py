"""handler.py の判定のテスト（AWS を呼ばない）。 python3 -m unittest discover -s infra/lambda/db_rotation_restart"""

import os
import sys
import types
import unittest
from unittest import mock

SECRET = "arn:aws:secretsmanager:ap-northeast-1:111122223333:secret:rds!db-abc"
os.environ.update(CLUSTER="c", SERVICE="backend", SECRET_ARN=SECRET, TOPIC_ARN="arn:topic")
sys.modules["boto3"] = types.SimpleNamespace(client=lambda name: mock.MagicMock(name=name))
sys.path.insert(0, os.path.dirname(__file__))
import handler  # noqa: E402


def event(event_name="RotationSucceeded", secret=SECRET):
    return {"detail": {"eventName": event_name, "additionalEventData": {"SecretId": secret}}}


class RestartTest(unittest.TestCase):
    def setUp(self):
        handler.ecs.reset_mock()
        handler.sns.reset_mock()
        handler.ecs.describe_services.return_value = {"services": [{"desiredCount": 1}]}

    def test_DBのパスワードが変わったらbackendを入れ替える(self):
        self.assertEqual(handler.handler(event(), None), "restarted")
        handler.ecs.update_service.assert_called_once_with(cluster="c", service="backend", forceNewDeployment=True)
        handler.sns.publish.assert_called_once()

    def test_夜間停止中は入れ替えない(self):
        handler.ecs.describe_services.return_value = {"services": [{"desiredCount": 0}]}
        self.assertEqual(handler.handler(event(), None), "stopped")
        handler.ecs.update_service.assert_not_called()

    def test_ほかのシークレットの変更では入れ替えない(self):
        self.assertEqual(handler.handler(event(secret="arn:other"), None), "skipped")
        handler.ecs.update_service.assert_not_called()

    def test_変更の開始では入れ替えない(self):
        self.assertEqual(handler.handler(event("RotationStarted"), None), "skipped")
        handler.ecs.update_service.assert_not_called()


if __name__ == "__main__":
    unittest.main()
