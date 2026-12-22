data "aws_caller_identity" "current" {}

# 1. Zip the Python file (Lambda needs a .zip)
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/autostop.py"
  output_path = "${path.module}/build/autostop.zip"
}

# 2. Log group, created by Terraform so we control retention
resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${var.project_name}"
  retention_in_days = 14
}

# 3. Role the Lambda runs as
data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "${var.project_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

data "aws_iam_policy_document" "lambda_permissions" {
  # Read the list of databases (this action can't be limited to specific DBs)
  statement {
    sid       = "DescribeDatabases"
    actions   = ["rds:DescribeDBInstances"]
    resources = ["*"]
  }

  # Publish alerts to its own topic only
  statement {
    sid       = "PublishAlerts"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]
  }

  # Stop ONLY databases that carry the tag AutoStop=true
  statement {
    sid       = "StopOnlyTaggedDatabases"
    actions   = ["rds:StopDBInstance"]
    resources = ["arn:aws:rds:${var.aws_region}:${data.aws_caller_identity.current.account_id}:db:*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/AutoStop"
      values   = ["true"]
    }
  }

  # Write logs to its own log group only
  statement {
    sid       = "WriteOwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.lambda.arn}:*"]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "autostop-permissions"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda_permissions.json
}

# 4. The function
resource "aws_lambda_function" "autostop" {
  function_name    = var.project_name
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.13"
  handler          = "autostop.lambda_handler"
  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      DRY_RUN = var.dry_run
      SNS_TOPIC_ARN = aws_sns_topic.alerts.arn
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy.lambda]
}

# 5. Role that EventBridge Scheduler uses to invoke the function
data "aws_iam_policy_document" "scheduler_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${var.project_name}-scheduler-role"
  assume_role_policy = data.aws_iam_policy_document.scheduler_trust.json
}

resource "aws_iam_role_policy" "scheduler" {
  name = "invoke-autostop"
  role = aws_iam_role.scheduler.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = aws_lambda_function.autostop.arn
    }]
  })
}

# 6. The schedule: every night at 23:00 India time
resource "aws_scheduler_schedule" "nightly" {
  name                         = "${var.project_name}-nightly"
  schedule_expression          = var.schedule
  schedule_expression_timezone = "Asia/Kolkata"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.autostop.arn
    role_arn = aws_iam_role.scheduler.arn
  }
}

# 7. Email alerts
resource "aws_sns_topic" "alerts" {
  name = "${var.project_name}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}   