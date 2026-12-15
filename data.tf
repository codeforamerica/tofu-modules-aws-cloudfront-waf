data "aws_acm_certificate" "imported" {
  for_each = var.certificate_imported ? toset(["this"]) : toset([])

  domain      = coalesce(var.certificate_domain, local.fqdn)
  statuses    = ["ISSUED"]
  types       = ["IMPORTED"]
  most_recent = true

  tags = {
    project     = var.project
    environment = var.environment
  }
}

data "aws_cloudfront_cache_policy" "policy" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "policy" {
  name = "Managed-${var.request_policy}"
}

data "aws_cloudfront_response_headers_policy" "policy" {
  name = "Managed-SimpleCORS"
}

data "aws_cloudfront_origin_request_policy" "s3_cors" {
  for_each = local.s3_enabled && var.cors != null ? toset(["this"]) : toset([])

  name = "Managed-CORS-S3Origin"
}

data "aws_lb" "origin" {
  for_each = local.service_alb_enabled ? toset(["this"]) : toset([])

  arn = var.origin_alb_arn
}

data "aws_lb_listener" "origin" {
  for_each = local.service_alb_enabled ? toset(["this"]) : toset([])

  load_balancer_arn = var.origin_alb_arn
  port              = 443
}

data "aws_route53_zone" "domain" {
  for_each = var.hosted_zone_id == null ? toset(["this"]) : toset([])

  name = var.domain
}
