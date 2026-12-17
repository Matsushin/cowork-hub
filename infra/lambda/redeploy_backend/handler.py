"""DB のパスワードの自動変更が終わったら、backend を入れ替える（db_password_rotation.tf）

backend はタスクの起動時に DB_PASSWORD を受け取るので、起動後にパスワードが変わると、
Solid Queue が DB につなぎ直せずに落ち続ける（2026-12-17）。新しいタスクを起動して、新しいパスワードを読み込ませる。
入れ替えは ECS が1台ずつ行い、新しいタスクが正常になってから古いタスクを止める（forceNewDeployment）。
"""

import json
import os

import boto3

ecs = boto3.client("ecs")

CLUSTER = os.environ["CLUSTER"]
SERVICE = os.environ["SERVICE"]


def handler(event, context):
    detail = event.get("detail") or {}
    response = ecs.update_service(cluster=CLUSTER, service=SERVICE, forceNewDeployment=True)
    print(json.dumps(
        {
            "redeployed": SERVICE,
            "eventName": detail.get("eventName"),
            "desiredCount": response["service"]["desiredCount"],
        },
        ensure_ascii=False,
    ))
