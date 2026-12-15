# Origin Access Control lets CloudFront authenticate to a private S3 bucket
# without making the bucket public.
resource "aws_cloudfront_origin_access_control" "s3" {
  for_each = local.s3_enabled ? toset(["this"]) : toset([])

  name                              = "${local.prefix}-s3"
  description                       = "Access to the ${local.fqdn} S3 origin."
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_cache_policy" "s3" {
  for_each = local.s3_enabled ? toset(["this"]) : toset([])

  name        = "${local.prefix}-s3"
  comment     = "Cache policy for the ${local.fqdn} S3 origin."
  min_ttl     = var.s3_origin.cache.min_ttl
  default_ttl = var.s3_origin.cache.default_ttl
  max_ttl     = var.s3_origin.cache.max_ttl

  parameters_in_cache_key_and_forwarded_to_origin {
    enable_accept_encoding_brotli = true
    enable_accept_encoding_gzip   = true

    cookies_config {
      cookie_behavior = "none"
    }

    headers_config {
      # Responses vary by Origin when CORS is configured, so it must be part of
      # the cache key to keep one origin's CORS headers from being served to
      # another.
      header_behavior = var.cors == null ? "none" : "whitelist"

      dynamic "headers" {
        for_each = var.cors == null ? toset([]) : toset(["this"])

        content {
          items = ["Origin"]
        }
      }
    }

    query_strings_config {
      query_string_behavior = "none"
    }
  }
}

resource "aws_cloudfront_response_headers_policy" "cors" {
  for_each = var.cors == null ? toset([]) : toset(["this"])

  name    = "${local.prefix}-cors"
  comment = "CORS headers for ${local.fqdn}."

  cors_config {
    access_control_allow_credentials = var.cors.allow_credentials
    access_control_max_age_sec       = var.cors.max_age
    origin_override                  = var.cors.origin_override

    access_control_allow_headers {
      items = var.cors.allow_headers
    }

    access_control_allow_methods {
      items = var.cors.allow_methods
    }

    access_control_allow_origins {
      items = var.cors.allow_origins
    }

    dynamic "access_control_expose_headers" {
      for_each = length(var.cors.expose_headers) > 0 ? toset(["this"]) : toset([])

      content {
        items = var.cors.expose_headers
      }
    }
  }
}
