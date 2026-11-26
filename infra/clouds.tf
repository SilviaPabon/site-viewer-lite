# Point clouds: private bucket, served only by CloudFront and only with a signed link.

# 1. The bucket. Same protection as the viewer bucket.
resource "aws_s3_bucket" "clouds" {
  bucket_prefix = "site-viewer-lite-clouds-"
  force_destroy = true # the .pts can be regenerated with `npm run setup`
}

resource "aws_s3_bucket_public_access_block" "clouds" {
  bucket                  = aws_s3_bucket.clouds.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Only our distribution may read it (same idea as viewer.tf).
data "aws_iam_policy_document" "clouds" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.clouds.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.main.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "clouds" {
  bucket = aws_s3_bucket.clouds.id
  policy = data.aws_iam_policy_document.clouds.json
}

# 2. The public key CloudFront uses to check signatures. Public: safe in git.
#    The private half is only in SSM (created by hand, never in Terraform state).
resource "aws_cloudfront_public_key" "clouds" {
  name        = "site-viewer-lite-clouds"
  encoded_key = file("${path.module}/keys/cloudfront-public.pem")
}

# A group of trusted keys: to rotate, add the new key here before removing the old one.
resource "aws_cloudfront_key_group" "clouds" {
  name  = "site-viewer-lite-clouds"
  items = [aws_cloudfront_public_key.clouds.id]
}

# 3. Where the private key lives. Only its name; the value never passes through Terraform.
data "aws_ssm_parameter" "cloud_key" {
  name            = "/site-viewer-lite/cloudfront-private-key"
  with_decryption = false # we only need its ARN
}

output "clouds_bucket" {
  value = aws_s3_bucket.clouds.id
}
