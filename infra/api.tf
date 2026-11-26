# API: API Gateway receives the request and runs the Lambda.

# 1. The code: zip of what `npm run build:lambda` produced.
data "archive_file" "api" {
  type        = "zip"
  source_dir  = "${path.module}/../api/dist/lambda"
  output_path = "${path.module}/.terraform/api.zip"
}

# 2. The identity the Lambda runs with. Only the Lambda service may use it.
data "aws_iam_policy_document" "api_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "api" {
  name               = "site-viewer-lite-api"
  assume_role_policy = data.aws_iam_policy_document.api_assume.json
}

# 3. Logs, deleted after two weeks.
resource "aws_cloudwatch_log_group" "api" {
  name              = "/aws/lambda/site-viewer-lite-api"
  retention_in_days = 14
}

# 4. The only permission: write to that log group.
data "aws_iam_policy_document" "api_logs" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.api.arn}:*"]
  }
}

resource "aws_iam_role_policy" "api_logs" {
  name   = "logs"
  role   = aws_iam_role.api.id
  policy = data.aws_iam_policy_document.api_logs.json
}

# 4b. Read the cloud-signing key, and nothing else in SSM.
#     The key uses the AWS-managed aws/ssm key, which already lets SSM decrypt for this account.
data "aws_iam_policy_document" "api_cloud_key" {
  statement {
    actions   = ["ssm:GetParameter"]
    resources = [data.aws_ssm_parameter.cloud_key.arn]
  }
}

resource "aws_iam_role_policy" "api_cloud_key" {
  name   = "cloud-key"
  role   = aws_iam_role.api.id
  policy = data.aws_iam_policy_document.api_cloud_key.json
}

# 5. The Lambda.
resource "aws_lambda_function" "api" {
  function_name    = "site-viewer-lite-api"
  role             = aws_iam_role.api.arn
  runtime          = "nodejs22.x"
  handler          = "lambda.handler" # file lambda.mjs, export `handler`
  filename         = data.archive_file.api.output_path
  source_code_hash = data.archive_file.api.output_base64sha256 # code changed -> update
  memory_size      = 512
  timeout          = 10

  environment {
    variables = {
      DATA_DIR          = "/var/task/data"
      NODE_ENV          = "production"
      CLOUD_KEY_PAIR_ID = aws_cloudfront_public_key.clouds.id   # which key CloudFront must use
      CLOUD_KEY_PARAM   = data.aws_ssm_parameter.cloud_key.name # where the private key is
    }
  }

  # After the first apply, CI owns the code: a local apply must not roll it back.
  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }

  depends_on = [aws_iam_role_policy.api_logs, aws_iam_role_policy.api_cloud_key]
}

# 6. API Gateway: every /api/... request goes to the Lambda.
resource "aws_apigatewayv2_api" "api" {
  name          = "site-viewer-lite"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "api" {
  api_id                 = aws_apigatewayv2_api.api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.api.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "api" {
  api_id    = aws_apigatewayv2_api.api.id
  route_key = "ANY /api/{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.api.id}"
}

# 7. Published version of the API, with throttling.
resource "aws_apigatewayv2_stage" "api" {
  api_id      = aws_apigatewayv2_api.api.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = 10 # requests per second
    throttling_burst_limit = 20 # short peaks
  }
}

# 8. Only this API may invoke the Lambda.
resource "aws_lambda_permission" "api" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.api.execution_arn}/*/*"
}

# Used by CloudFront for /api/*: cache nothing, forward everything (Authorization included).
data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}
