# Viewer: private bucket, readable only through CloudFront.
resource "aws_s3_bucket" "viewer" {
  bucket_prefix = "site-viewer-lite-" # AWS adds a unique suffix
  force_destroy = true                # `destroy` also deletes the files: they can be rebuilt
}

# Protect the bucket from public access, even if a policy is misconfigured.
resource "aws_s3_bucket_public_access_block" "viewer" {
  bucket                  = aws_s3_bucket.viewer.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# CloudFront signs its requests to S3 so the bucket can recognise it.
resource "aws_cloudfront_origin_access_control" "viewer" {
  name                              = "site-viewer-lite"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# Policies maintained by AWS, looked up by name.
data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_response_headers_policy" "security" {
  name = "Managed-SecurityHeadersPolicy"
}

# domain_name is where search files, origin_access_control_id is how CloudFront signs requests to S3. 
resource "aws_cloudfront_distribution" "main" {
  enabled             = true
  aliases             = [var.domain_name] # CloudFront also answers on our domain
  default_root_object = "index.html"
  price_class         = "PriceClass_100" # cheapest set of edge locations

  origin {
    origin_id                = "viewer"
    domain_name              = aws_s3_bucket.viewer.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.viewer.id
  }

  origin {
    origin_id   = "api"
    domain_name = trimprefix(aws_apigatewayv2_api.api.api_endpoint, "https://")
    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  # /api/* goes to API Gateway; everything else to the viewer bucket.
  ordered_cache_behavior {
    path_pattern               = "/api/*"
    target_origin_id           = "api"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_except_host.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
  }

  origin {
    origin_id                = "clouds"
    domain_name              = aws_s3_bucket.clouds.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.viewer.id # same signing, other bucket
  }

  # /clouds/* only with a valid signed link. CloudFront checks the signature, the API decided the user.
  ordered_cache_behavior {
    path_pattern               = "/clouds/*"
    target_origin_id           = "clouds"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = false # binary; keeps Content-Length for the progress bar
    trusted_key_groups         = [aws_cloudfront_key_group.clouds.id]
    cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id # ignores ?Policy=..., so links share the cache
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
  }

  default_cache_behavior {
    target_origin_id           = "viewer"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.site.certificate_arn # only once issued
    ssl_support_method       = "sni-only"                                          # free; "vip" costs a lot
    minimum_protocol_version = "TLSv1.2_2021"
  }
}

# Only this distribution may read the bucket.
data "aws_iam_policy_document" "viewer" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.viewer.arn}/*"]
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

resource "aws_s3_bucket_policy" "viewer" {
  bucket = aws_s3_bucket.viewer.id
  policy = data.aws_iam_policy_document.viewer.json
}

output "url" {
  value = "https://${var.domain_name}"
}

output "viewer_bucket" {
  value = aws_s3_bucket.viewer.id
}
