# --- DB のパスワードが自動で変わったら backend を入れ替える ---
# RDS のパスワードは Secrets Manager が7日ごとに自動で変える（rds.tf の manage_master_user_password）。
# backend はタスクの起動時にパスワードを受け取る（ecs.tf の DB_PASSWORD）ので、動いているタスクは古いパスワードのまま。
# 2026-12-17：09:10 の変更のあと、Solid Queue のプロセスが DB に弾かれて落ちては立ち上げ直されるのを1時間に約5,000回繰り返し、
# 17:21 にタスクが入れ替わるまで、ジョブが止まり CPU・メモリのアラームが鳴った。
# 夜間停止明け（3:00）の起動で読み直すので、困るのは「変わった日の、変わってから夜の停止まで」。
#
# 流れ：Secrets Manager の RotationSucceeded（CloudTrail 経由で EventBridge に届く。証跡の設定は要らない）
#       → Lambda（lambda/db_rotation_restart/handler.py）→ ECS の forceNewDeployment（新しいタスクが正常になってから古いタスクを止める）
# 定期ジョブ（scheduler.tf）は毎回新しいタスクで動くので、入れ替えは要らない。
# 費用：週に1回動くだけで、無料枠の範囲

data "archive_file" "db_rotation_restart" {
  type        = "zip"
  source_file = "${path.module}/lambda/db_rotation_restart/handler.py"
  output_path = "${path.module}/.build/db_rotation_restart.zip"
}

resource "aws_iam_role" "db_rotation_restart" {
  name               = "${var.project}-db-rotation-restart"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "db_rotation_restart" {
  statement {
    actions   = ["ecs:DescribeServices", "ecs:UpdateService"]
    resources = [aws_ecs_service.app["backend"].id]
  }
  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]
  }
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.db_rotation_restart.arn}:*"]
  }
}

resource "aws_iam_role_policy" "db_rotation_restart" {
  name   = "restart-backend"
  role   = aws_iam_role.db_rotation_restart.id
  policy = data.aws_iam_policy_document.db_rotation_restart.json
}

resource "aws_cloudwatch_log_group" "db_rotation_restart" {
  name              = "/aws/lambda/${var.project}-db-rotation-restart"
  retention_in_days = 14
}

resource "aws_lambda_function" "db_rotation_restart" {
  function_name    = "${var.project}-db-rotation-restart"
  description      = "DB のパスワードが自動で変わったら backend を入れ替える"
  role             = aws_iam_role.db_rotation_restart.arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  filename         = data.archive_file.db_rotation_restart.output_path
  source_code_hash = data.archive_file.db_rotation_restart.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      CLUSTER    = aws_ecs_cluster.main.name
      SERVICE    = aws_ecs_service.app["backend"].name
      SECRET_ARN = local.db_secret_arn
      TOPIC_ARN  = aws_sns_topic.alerts.arn
    }
  }

  depends_on = [aws_cloudwatch_log_group.db_rotation_restart, aws_iam_role_policy.db_rotation_restart]
}

resource "aws_cloudwatch_event_rule" "db_rotation_restart" {
  name        = "${var.project}-db-rotation-restart"
  description = "RDS のパスワード（Secrets Manager）の自動の変更が完了した"
  event_pattern = jsonencode({
    source      = ["aws.secretsmanager"]
    detail-type = ["AWS Service Event via CloudTrail"]
    detail = {
      eventName           = ["RotationSucceeded"]
      additionalEventData = { SecretId = [local.db_secret_arn] }
    }
  })
}

resource "aws_cloudwatch_event_target" "db_rotation_restart" {
  rule = aws_cloudwatch_event_rule.db_rotation_restart.name
  arn  = aws_lambda_function.db_rotation_restart.arn
}

resource "aws_lambda_permission" "db_rotation_restart" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.db_rotation_restart.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.db_rotation_restart.arn
}

# 入れ替えの Lambda が失敗したら知らせる（失敗すると、次の夜間停止まで古いパスワードのままになるため）
resource "aws_cloudwatch_metric_alarm" "db_rotation_restart_errors" {
  alarm_name          = "${local.alarm_prefix}db-rotation-restart-errors"
  alarm_description   = "DB のパスワードの変更のあとの backend の入れ替えに失敗した。手で aws ecs update-service --force-new-deployment する。ログは ${aws_cloudwatch_log_group.db_rotation_restart.name}"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = aws_lambda_function.db_rotation_restart.function_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}
