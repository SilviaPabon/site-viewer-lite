# Own domain: site-viewer-lite.<your domain>. DNS stays in Hostinger (no Route 53: it is not free).

variable "domain_name" {
  description = "Full subdomain, e.g. site-viewer-lite.example.com (set in terraform.tfvars)"
  type        = string
}

# 1. Free HTTPS certificate. AWS issues it once a DNS record proves we own the domain.
resource "aws_acm_certificate" "site" {
  provider          = aws.us_east_1
  domain_name       = var.domain_name
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true # a new certificate is ready before the old one goes
  }
}

# 2. Waits until the certificate is issued (after you add the record in Hostinger).
resource "aws_acm_certificate_validation" "site" {
  provider        = aws.us_east_1
  certificate_arn = aws_acm_certificate.site.arn
}

# Records to add in Hostinger. Remove the trailing dot and the domain part if the panel asks only for the name.
output "dns_records" {
  value = {
    validation = {
      type  = "CNAME"
      name  = one(aws_acm_certificate.site.domain_validation_options).resource_record_name
      value = one(aws_acm_certificate.site.domain_validation_options).resource_record_value
    }
    site = {
      type  = "CNAME"
      name  = var.domain_name
      value = aws_cloudfront_distribution.main.domain_name
    }
  }
}
