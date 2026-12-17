# --- DB のパスワードの自動変更のあと、backend を入れ替える ---
# RDS が Secrets Manager で管理するパスワード（rds.tf の manage_master_user_password）は7日ごとに自動で変わる。
# backend はタスクの起動時に DB_PASSWORD を受け取る（ecs.tf）ので、起動後に変わると古いパスワードのままになる。
#   - 2026-12-17：09:10 に変更。Solid Queue が DB につなぎ直せず約1秒ごとに落ち続け、CPU・メモリのアラームが鳴った（17:21 まで）
# パスワードの変更が終わったら（RotationSucceeded）、backend を入れ替えて（forceNewDeployment）新しいパスワードを読み込ませる。
#
# 流れ：Secrets Manager の RotationSucceeded（CloudTrail の管理イベント経由）→ EventBridge のルール
#       → Lambda（lambda/redeploy_backend/handler.py）→ ECS の UpdateService（forceNewDeployment）
# 入れ替えは ECS が行う（新しいタスクが正常になってから古いタスクを止める）。夜間停止中（目標0台）に変わったときは、
# 台数が0のままなので何も起きない。翌朝の起動が新しいパスワードを読み込む。
# 入れ替えが済むと、service_notifications.tf の通知（デプロイの完了）が Slack に届く。
# 費用：Lambda は週に1回動くだけで、無料枠の範囲

data "archive_file" "redeploy_backend" {
  type        = "zip"
  source_file = "${path.module}/lambda/redeploy_backend/handler.py"
  output_path = "${path.module}/.build/redeploy_backend.zip"
}

resource "aws_iam_role" "redeploy_backend" {
  name               = "${var.project}-redeploy-backend"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "redeploy_backend" {
  statement {
    # backend のサービスだけ
    actions   = ["ecs:UpdateService"]
    resources = [aws_ecs_service.app["backend"].id]
  }
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.redeploy_backend.arn}:*"]
  }
}

resource "aws_iam_role_policy" "redeploy_backend" {
  name   = "redeploy"
  role   = aws_iam_role.redeploy_backend.id
  policy = data.aws_iam_policy_document.redeploy_backend.json
}

resource "aws_cloudwatch_log_group" "redeploy_backend" {
  name              = "/aws/lambda/${var.project}-redeploy-backend"
  retention_in_days = 14
}

resource "aws_lambda_function" "redeploy_backend" {
  function_name    = "${var.project}-redeploy-backend"
  description      = "DB のパスワードの自動変更のあと、backend を入れ替える"
  role             = aws_iam_role.redeploy_backend.arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  filename         = data.archive_file.redeploy_backend.output_path
  source_code_hash = data.archive_file.redeploy_backend.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      CLUSTER = aws_ecs_cluster.main.name
      SERVICE = "backend"
    }
  }

  depends_on = [aws_cloudwatch_log_group.redeploy_backend, aws_iam_role_policy.redeploy_backend]
}

resource "aws_cloudwatch_event_rule" "db_password_rotated" {
  name        = "${var.project}-db-password-rotated"
  description = "RDS が管理する DB のパスワードの自動変更が成功した（Secrets Manager の RotationSucceeded）"
  event_pattern = jsonencode({
    source      = ["aws.secretsmanager"]
    detail-type = ["AWS Service Event via CloudTrail"]
    detail = {
      eventName           = ["RotationSucceeded"]
      additionalEventData = { SecretId = [local.db_secret_arn] }
    }
  })
}

resource "aws_cloudwatch_event_target" "db_password_rotated" {
  rule = aws_cloudwatch_event_rule.db_password_rotated.name
  arn  = aws_lambda_function.redeploy_backend.arn

  retry_policy {
    maximum_retry_attempts       = 2
    maximum_event_age_in_seconds = 3600
  }
}

resource "aws_lambda_permission" "redeploy_backend" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.redeploy_backend.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.db_password_rotated.arn
}

# 入れ替えの Lambda が失敗したら知らせる（失敗すると backend が古いパスワードのままになるため）
resource "aws_cloudwatch_metric_alarm" "redeploy_backend_errors" {
  alarm_name          = "${local.alarm_prefix}redeploy-backend-errors"
  alarm_description   = "DB のパスワードの変更後に backend を入れ替える Lambda が失敗した。backend が古いパスワードのままなので、`aws ecs update-service --cluster ${aws_ecs_cluster.main.name} --service backend --force-new-deployment` で入れ替える。ログは ${aws_cloudwatch_log_group.redeploy_backend.name}"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = aws_lambda_function.redeploy_backend.function_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}
