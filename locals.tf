locals {
  fqdn = join(".", compact([local.subdomain, var.domain]))
  # Drop SANs that duplicate the primary certificate name; ACM rejects that.
  certificate_sans = [
    for name in var.certificate_sans : name if name != local.fqdn
  ]
  # CloudFront aliases must be unique; keep the primary FQDN first.
  aliases = distinct(concat([local.fqdn], [
    for name in var.extra_aliases : name if name != local.fqdn
  ]))
  hosted_zone_id = var.hosted_zone_id == null ? data.aws_route53_zone.domain["this"].zone_id : var.hosted_zone_id
  subdomain      = var.subdomain != null ? var.subdomain : var.environment
  prefix         = join("-", compact([var.project, var.environment]))
  tags           = merge(var.tags, { domain : local.fqdn })

  # An S3 origin, when configured, becomes the default origin.
  s3_enabled = var.s3_origin != null

  # The service origin (ALB or custom domain) is always present unless an S3
  # origin is configured and no service origin was requested.
  service_enabled = (var.s3_origin == null
    || var.use_custom_origin
    || try(length(var.origin_alb_arn), 0) > 0
  )
  service_alb_enabled = local.service_enabled && !var.use_custom_origin

  # When using a custom origin, use the provided domain or construct one.
  # Otherwise, use the DNS name of the origin ALB.
  origin_domain = (local.service_enabled
    ? (var.use_custom_origin
      ? coalesce(var.origin_domain, join(".", compact(["origin", local.subdomain, var.domain])))
      : data.aws_lb.origin["this"].dns_name
    )
    : null
  )

  # Origin IDs, and the origin served by the default cache behavior.
  s3_origin_id      = "s3"
  default_origin_id = local.s3_enabled ? local.s3_origin_id : local.origin_domain
}
