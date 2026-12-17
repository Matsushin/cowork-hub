"""handler.py のテスト（AWS を呼ばない）。 python3 -m unittest discover -s infra/lambda/redeploy_backend"""

import os
import sys
import types
import unittest
from unittest import mock

os.environ.update(CLUSTER="cowork-hub", SERVICE="backend")
sys.modules["boto3"] = types.SimpleNamespace(client=lambda name: mock.MagicMock(name=name))
sys.path.insert(0, os.path.dirname(__file__))
import handler  # noqa: E402


class HandlerTest(unittest.TestCase):
    def setUp(self):
        handler.ecs.reset_mock()
        handler.ecs.update_service.return_value = {"service": {"desiredCount": 1}}

    def test_backend_だけを強制的に入れ替える(self):
        handler.handler({"detail": {"eventName": "RotationSucceeded"}}, None)
        handler.ecs.update_service.assert_called_once_with(cluster="cowork-hub", service="backend", forceNewDeployment=True)

    def test_夜間停止中で目標0台でも失敗しない(self):
        handler.ecs.update_service.return_value = {"service": {"desiredCount": 0}}
        handler.handler({"detail": {"eventName": "RotationSucceeded"}}, None)
        handler.ecs.update_service.assert_called_once()

    def test_detailが無くても動く(self):
        handler.handler({}, None)
        handler.ecs.update_service.assert_called_once()


if __name__ == "__main__":
    unittest.main()
