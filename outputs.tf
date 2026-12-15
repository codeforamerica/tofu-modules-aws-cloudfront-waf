output "application_integration_url" {
  description = <<-EOT
    URL for the AWS WAF application integration SDK (CAPTCHA/Challenge JavaScript
    API). Embed the challenge.js or jsapi.js script from this URL to mint tokens
    in the browser.
    EOT
  value       = aws_wafv2_web_acl.waf.application_integration_url
}

output "distribution_arn" {
  description = <<-EOT
    CloudFront distribution ARN. Use this to grant the distribution access to
    other resources, such as a KMS key used to encrypt an S3 origin bucket.
    EOT
  value       = aws_cloudfront_distribution.waf.arn
}

output "distribution_domain_name" {
  description = "CloudFront distribution domain name (for example d111111abcdef8.cloudfront.net)."
  value       = aws_cloudfront_distribution.waf.domain_name
}

output "distribution_hosted_zone_id" {
  description = "Route53 hosted zone ID for CloudFront alias records."
  value       = aws_cloudfront_distribution.waf.hosted_zone_id
}

output "distribution_id" {
  description = "CloudFront distribution ID."
  value       = aws_cloudfront_distribution.waf.id
}

output "s3_bucket_policy_statement" {
  description = <<-EOT
    Bucket policy statement that allows the distribution to read from the S3
    origin through Origin Access Control. Add it to the bucket's policy. `null`
    when `s3_origin` is not set.
    EOT
  value = local.s3_enabled ? {
    Sid       = "AllowCloudFrontServicePrincipalReadOnly"
    Effect    = "Allow"
    Principal = { Service = "cloudfront.amazonaws.com" }
    Action    = "s3:GetObject"
    Resource  = "${var.s3_origin.bucket_arn}/*"
    Condition = {
      StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.waf.arn }
    }
  } : null
}
