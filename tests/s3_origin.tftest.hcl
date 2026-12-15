mock_provider "aws" {
  mock_data "aws_lb" {
    defaults = {
      dns_name = "alb.example.com"
    }
  }

  mock_data "aws_route53_zone" {
    defaults = {
      zone_id = "Z0000000000000"
    }
  }

  mock_data "aws_lb_listener" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/example/abc/def"
    }
  }

  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_wafv2_web_acl" {
    defaults = {
      arn = "arn:aws:wafv2:us-east-1:123456789012:global/webacl/example/00000000-0000-0000-0000-000000000000"
    }
  }
}

variables {
  domain         = "example.com"
  log_bucket     = "logs.s3.amazonaws.com"
  log_group      = "arn:aws:logs:us-east-1:123456789012:log-group:aws-waf-logs-example"
  project        = "example"
  environment    = "test"
  origin_alb_arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/example/abc"
}

run "baseline_is_unchanged" {
  command = plan

  assert {
    condition     = length(aws_cloudfront_origin_access_control.s3) == 0
    error_message = "No OAC should be created without an S3 origin."
  }

  assert {
    condition     = length(aws_cloudfront_cache_policy.s3) == 0 && length(aws_cloudfront_response_headers_policy.cors) == 0
    error_message = "No custom cache or response headers policy without S3 or CORS."
  }

  assert {
    condition     = length(aws_cloudfront_vpc_origin.this) == 1 && length(aws_lb_listener_certificate.origin) == 1
    error_message = "ALB origin resources should still be created."
  }

  assert {
    condition     = aws_cloudfront_distribution.waf.default_cache_behavior[0].response_headers_policy_id == data.aws_cloudfront_response_headers_policy.policy.id
    error_message = "SimpleCORS should be retained by default."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.waf.origin) == 1 && length(aws_cloudfront_distribution.waf.ordered_cache_behavior) == 0
    error_message = "Baseline should have a single origin and no ordered behaviors."
  }

  assert {
    condition     = output.s3_bucket_policy_statement == null
    error_message = "No bucket policy statement without an S3 origin."
  }
}

run "s3_with_service_origin" {
  command = plan

  variables {
    s3_origin = {
      bucket_arn                  = "arn:aws:s3:::example-ui"
      bucket_regional_domain_name = "example-ui.s3.us-east-1.amazonaws.com"
      default_root_object         = "index.html"
    }
    redirect_paths = [{
      path_pattern = "/old"
      function_arn = "arn:aws:cloudfront::123456789012:function/redirect"
    }]
  }

  assert {
    condition     = length(aws_cloudfront_distribution.waf.origin) == 2
    error_message = "Expected S3 and service origins."
  }

  assert {
    condition     = aws_cloudfront_distribution.waf.default_cache_behavior[0].target_origin_id == "s3"
    error_message = "S3 should be the default origin."
  }

  assert {
    condition     = aws_cloudfront_distribution.waf.default_cache_behavior[0].allowed_methods == toset(["GET", "HEAD"])
    error_message = "S3 behavior should be read-only without CORS."
  }

  assert {
    condition     = aws_cloudfront_distribution.waf.ordered_cache_behavior[0].path_pattern == "/old"
    error_message = "Redirect behaviors must precede the service behavior."
  }

  assert {
    condition     = aws_cloudfront_distribution.waf.ordered_cache_behavior[1].path_pattern == "/api/*"
    error_message = "Service origin should be routed at the default path pattern."
  }

  assert {
    condition     = aws_cloudfront_distribution.waf.default_root_object == "index.html"
    error_message = "default_root_object should be set from s3_origin."
  }

  assert {
    condition     = aws_cloudfront_cache_policy.s3["this"].default_ttl == 86400
    error_message = "Default TTL should be one day."
  }

  assert {
    condition     = aws_cloudfront_cache_policy.s3["this"].parameters_in_cache_key_and_forwarded_to_origin[0].headers_config[0].header_behavior == "none"
    error_message = "No headers in the cache key without CORS."
  }
}

run "s3_only" {
  command = plan

  variables {
    origin_alb_arn = null
    s3_origin = {
      bucket_arn                  = "arn:aws:s3:::example-ui"
      bucket_regional_domain_name = "example-ui.s3.us-east-1.amazonaws.com"
    }
  }

  assert {
    condition     = length(aws_cloudfront_distribution.waf.origin) == 1
    error_message = "Only the S3 origin should exist."
  }

  assert {
    condition     = length(aws_cloudfront_vpc_origin.this) == 0 && length(aws_lb_listener_certificate.origin) == 0
    error_message = "ALB resources must not be created for an S3-only distribution."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.waf.ordered_cache_behavior) == 0
    error_message = "No service behavior for an S3-only distribution."
  }
}

run "s3_with_cors_and_ttls" {
  command = plan

  variables {
    s3_origin = {
      bucket_arn                  = "arn:aws:s3:::example-ui"
      bucket_regional_domain_name = "example-ui.s3.us-east-1.amazonaws.com"
      cache = {
        default_ttl = 3600
        max_ttl     = 7200
      }
    }
    cors = {
      allow_origins  = ["https://app.example.org"]
      expose_headers = ["ETag"]
    }
  }

  assert {
    condition     = length(aws_cloudfront_response_headers_policy.cors) == 1
    error_message = "A custom CORS policy should be created."
  }

  assert {
    condition     = aws_cloudfront_cache_policy.s3["this"].parameters_in_cache_key_and_forwarded_to_origin[0].headers_config[0].header_behavior == "whitelist"
    error_message = "Origin must be part of the cache key when CORS is configured."
  }

  assert {
    condition     = aws_cloudfront_cache_policy.s3["this"].default_ttl == 3600 && aws_cloudfront_cache_policy.s3["this"].max_ttl == 7200
    error_message = "Custom TTLs should be applied."
  }

  assert {
    condition     = aws_cloudfront_distribution.waf.default_cache_behavior[0].allowed_methods == toset(["GET", "HEAD", "OPTIONS"])
    error_message = "Preflight requests should be allowed with CORS."
  }
}

run "cors_without_s3_replaces_simple_cors" {
  command = plan

  variables {
    cors = {
      allow_origins = ["https://app.example.org"]
    }
  }

  assert {
    condition     = length(aws_cloudfront_response_headers_policy.cors) == 1 && length(aws_cloudfront_cache_policy.s3) == 0
    error_message = "CORS alone should only add the response headers policy."
  }
}

run "credentials_with_wildcard_fails" {
  command = plan

  variables {
    cors = {
      allow_origins     = ["*"]
      allow_credentials = true
    }
  }

  expect_failures = [var.cors]
}

run "invalid_ttl_order_fails" {
  command = plan

  variables {
    s3_origin = {
      bucket_arn                  = "arn:aws:s3:::example-ui"
      bucket_regional_domain_name = "example-ui.s3.us-east-1.amazonaws.com"
      cache                       = { min_ttl = 100, default_ttl = 10 }
    }
  }

  expect_failures = [var.s3_origin]
}

run "alb_required_without_s3_or_custom_origin" {
  command = plan

  variables {
    origin_alb_arn = null
  }

  expect_failures = [var.origin_alb_arn]
}
