# CI: GitHub Actions deploys code from the `dev` branch, without stored AWS passwords (OIDC).

data "aws_caller_identity" "current" {}

# 1. "AWS trusts tokens issued by GitHub." It was created by hand earlier; import adopts it.
import {
  to = aws_iam_openid_connect_provider.github
  id = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# 2. Who may use the role: only this repository, only when running on `dev`.
data "aws_iam_policy_document" "github_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      # GitHub adds the owner and repo numeric ids: a deleted and re-created repo with the same name gets new ids.
      values = ["repo:SilviaPabon@62608580/site-viewer-lite@1449696856:ref:refs/heads/dev"]
    }
  }
}

resource "aws_iam_role" "github" {
  name                 = "site-viewer-lite-github-deploy"
  assume_role_policy   = data.aws_iam_policy_document.github_assume.json
  max_session_duration = 3600
}

# 3. What the role may do: deploy code. It cannot change infrastructure, IAM or read the clouds.
data "aws_iam_policy_document" "github_deploy" {
  statement {
    sid       = "ViewerFiles"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.viewer.arn]
  }
  statement {
    sid       = "ViewerObjects"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.viewer.arn}/*"]
  }
  statement {
    sid       = "CheckCloudsExist" # list names only, never download
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.clouds.arn]
  }
  statement {
    sid       = "RefreshCache"
    actions   = ["cloudfront:CreateInvalidation"]
    resources = [aws_cloudfront_distribution.main.arn]
  }
  statement {
    sid       = "LambdaCode"
    actions   = ["lambda:UpdateFunctionCode", "lambda:GetFunctionConfiguration"]
    resources = [aws_lambda_function.api.arn]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "deploy"
  role   = aws_iam_role.github.id
  policy = data.aws_iam_policy_document.github_deploy.json
}

# Values for the GitHub repository variables.
output "github_role_arn" {
  value = aws_iam_role.github.arn
}

output "distribution_id" {
  value = aws_cloudfront_distribution.main.id
}
