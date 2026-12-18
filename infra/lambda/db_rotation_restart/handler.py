"""DB のパスワードが自動で変わったら backend を入れ替える（db_rotation_restart.tf）

backend はタスクの起動時に DB のパスワードを環境変数で受け取るので、パスワードが変わっても動いているタスクは古いまま。
つなぎ直すときに弾かれ、Solid Queue のプロセスが落ちては立ち上げ直されるのを繰り返して CPU・メモリを使い切る
（2026-12-17、09:10 の変更から 17:21 の入れ替えまで、ジョブが止まり CPU・メモリのアラームが鳴った）。

Secrets Manager の RotationSucceeded（変更の完了）を受けて、backend を新しいタスクに入れ替える（forceNewDeployment）。
新しいタスクが正常になってから古いタスクを止めるので、画面は止まらない。
夜間停止中（目標0台）は入れ替えない。朝の起動で新しいパスワードを読む。
入れ替えの完了は、デプロイの完了の通知（service_notify）で届く。
"""

import json
import os

import boto3

ecs = boto3.client("ecs")
sns = boto3.client("sns")

CLUSTER = os.environ["CLUSTER"]
SERVICE = os.environ["SERVICE"]
SECRET_ARN = os.environ["SECRET_ARN"]
TOPIC_ARN = os.environ["TOPIC_ARN"]


def notify(title, description):
    message = {
        "version": "1.0",
        "source": "custom",
        "content": {"textType": "client-markdown", "title": title, "description": description},
    }
    sns.publish(TopicArn=TOPIC_ARN, Message=json.dumps(message, ensure_ascii=False))


def secret_id(event):
    detail = event.get("detail", {})
    return (detail.get("additionalEventData") or {}).get("SecretId") or ""


def handler(event, _context):
    detail = event.get("detail", {})
    # ルールで絞っているが、念のためここでも確かめる（ほかのシークレットの変更では入れ替えない）
    if detail.get("eventName") != "RotationSucceeded" or secret_id(event) != SECRET_ARN:
        print(json.dumps({"skipped": "not the DB secret", "eventName": detail.get("eventName")}))
        return "skipped"

    service = ecs.describe_services(cluster=CLUSTER, services=[SERVICE])["services"][0]
    if service["desiredCount"] == 0:
        print(json.dumps({"skipped": "service is stopped (night stop)"}))
        return "stopped"

    ecs.update_service(cluster=CLUSTER, service=SERVICE, forceNewDeployment=True)
    notify(
        ":key: DB のパスワードが自動で変わりました",
        f"{SERVICE} を新しいパスワードで入れ替えています。完了するとデプロイ完了の通知が届きます",
    )
    print(json.dumps({"restarted": SERVICE}))
    return "restarted"
