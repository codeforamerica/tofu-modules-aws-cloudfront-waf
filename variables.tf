variable "domain" {
  type        = string
  description = "Domain used for this deployment."
}

variable "certificate_domain" {
  type        = string
  description = <<-EOT
    Domain for the imported certificate, if different from the endpoint. Used in
    conjunction with `certificate_imported`.
    EOT
  default     = null
}

variable "certificate_imported" {
  type        = bool
  description = <<-EOT
    Look up an imported certificate instead of creating a managed one.
    EOT
  default     = false
}

variable "certificate_sans" {
  type        = list(string)
  description = <<-EOT
    Additional subject alternative names for the managed ACM certificate. Use
    this for wildcard names such as `*.example.org` when the origin ALB must
    terminate TLS for hostnames beyond the primary distribution FQDN. Names that
    match the primary FQDN are ignored. Only applies when `certificate_imported`
    is `false`.
    EOT
  default     = []
}

variable "cors" {
  type = object({
    allow_origins     = list(string)
    allow_methods     = optional(list(string), ["GET", "HEAD"])
    allow_headers     = optional(list(string), ["*"])
    expose_headers    = optional(list(string), [])
    max_age           = optional(number, 600)
    allow_credentials = optional(bool, false)
    origin_override   = optional(bool, true)
  })
  description = <<-EOT
    CORS configuration for the default cache behavior, applied with a custom
    response headers policy. When unset, the AWS managed `SimpleCORS` policy is
    used. `allow_origins` may contain `"*"` unless `allow_credentials` is
    `true`. `origin_override` controls whether these headers replace any CORS
    headers sent by the origin.
    EOT
  default     = null

  validation {
    condition     = var.cors == null || length(var.cors.allow_origins) > 0
    error_message = "cors.allow_origins must contain at least one origin."
  }

  validation {
    condition = var.cors == null || alltrue([
      for m in var.cors.allow_methods :
      contains(["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE", "ALL"], m)
    ])
    error_message = <<-EOT
      cors.allow_methods must only contain GET, HEAD, OPTIONS, PUT, POST, PATCH,
      DELETE, or ALL.
      EOT
  }

  validation {
    condition = (var.cors == null
      || !var.cors.allow_credentials
      || !contains(var.cors.allow_origins, "*")
    )
    error_message = "cors.allow_credentials can not be combined with a wildcard (\"*\") origin."
  }
}

variable "custom_headers" {
  type        = map(string)
  description = "Custom headers to send to the origin."
  default     = {}
}

variable "environment" {
  type        = string
  description = "Environment for the deployment."
  default     = "development"
}

variable "extra_aliases" {
  type        = list(string)
  description = <<-EOT
    Additional CloudFront alternate domain names beyond the primary FQDN.
    Use this for wildcard names such as `*.example.org` when the distribution
    must accept hostnames other than the primary FQDN. Each alias must be
    covered by the viewer certificate (see `certificate_sans`). Duplicates of
    the primary FQDN are ignored.
    EOT
  default     = []
}

variable "hosted_zone_id" {
  type        = string
  description = "ID of the hosted zone for the domain, leave empty to have this module look it up."
  default     = null
}

variable "ip_set_rules" {
  type = map(object({
    name     = optional(string, null)
    action   = optional(string, "allow")
    priority = optional(number, null)
    arn      = string
  }))
  description = "Custom IP Set rules for the WAF."
  default     = {}
}

variable "log_bucket" {
  type        = string
  description = "S3 Bucket to send logs to."
}

variable "log_group" {
  type        = string
  description = "CloudWatch log group to send WAF logs to."
}

variable "minimum_protocol_version" {
  type        = string
  description = "Minimum CloudWatch TLS security policy."
  default     = "TLSv1.2_2025"

  validation {
    condition = contains(
      ["TLSv1.2_2021", "TLSv1.2_2025", "TLSv1.3_2025"],
      var.minimum_protocol_version
    )
    error_message = <<-EOT
      Minimum protocol version must be one of: TLSv1.2_2021, TLSv1.2_2025,
      TLSv1.3_2025
    EOT
  }
}

variable "origin_alb_arn" {
  type        = string
  description = <<-EOT
    ARN of the Application Load Balancer this deployment will point to. Required
    unless `use_custom_origin` is set to `true` or `s3_origin` is set.
    EOT
  default     = null

  validation {
    condition = (var.use_custom_origin
      || var.s3_origin != null
      || (var.origin_alb_arn != null && var.origin_alb_arn != "")
    )
    error_message = <<-EOT
      origin_alb_arn must be set to a non-empty value unless use_custom_origin
      is true or s3_origin is set.
      EOT
  }
}

variable "origin_domain" {
  type        = string
  description = <<-EOT
    Optional custom origin domain to point to. Defaults to
    `origin.subdomain.domain`. Only used if `use_custom_origin` is set to
    `true`.
    EOT
  default     = null
}

variable "bot_control" {
  type = object({
    enable           = optional(bool, false)
    inspection_level = optional(string, "COMMON")
    version          = optional(string, null)
    rule_actions     = optional(map(string), {})
  })
  description = <<-EOT
    Bot Control managed rule group configuration. `version` pins a static
    version of the rule group (e.g. `Version_8.0`); when unset, AWS's default
    version is used. `rule_actions` maps a Bot
    Control sub-rule name (e.g. `CategoryAdvertising`, `TGT_VolumetricSession`)
    to a custom action (`allow`, `block`, `captcha`, `challenge`, or `count`),
    overriding AWS's default action for that sub-rule. Only sub-rules that belong
    to the selected `inspection_level` can be overridden.
    EOT
  default     = {}

  validation {
    condition     = contains(["COMMON", "TARGETED"], var.bot_control.inspection_level)
    error_message = "inspection_level must be either \"COMMON\" or \"TARGETED\"."
  }

  validation {
    condition     = var.bot_control.version == null || can(regex("^Version_[0-9]+\\.[0-9]+$", var.bot_control.version))
    error_message = "version must be null or match \"Version_<major>.<minor>\" (e.g. \"Version_8.0\")."
  }

  validation {
    condition     = alltrue([for a in values(var.bot_control.rule_actions) : contains(["allow", "block", "captcha", "challenge", "count"], a)])
    error_message = "Each rule_actions value must be one of \"allow\", \"block\", \"captcha\", \"challenge\", or \"count\"."
  }
}

variable "passive" {
  type        = bool
  description = <<-EOT
    Enable passive mode for the WAF, counting all requests rather than blocking.
    EOT
  default     = false
}

variable "project" {
  type        = string
  description = "Project that these resources are supporting."
}

variable "rate_limit_rules" {
  type = map(object({
    name     = optional(string, null)
    action   = optional(string, "block")
    limit    = optional(number, 10)
    window   = optional(number, 60)
    priority = optional(number, null)
  }))
  description = "Rate limiting configuration for the WAF."
  default     = {}
}

variable "redacted_headers" {
  type        = map(string)
  description = <<-EOT
    Headers to redact from logs. Keys are the header names, and values are the
    action to take. Valid actions are `"HASH"` and `"SUBSTITUTION"`.
    EOT
  default = {
    # Hash these so repeated tokens can be correlated across requests.
    "authorization"            = "HASH"
    "proxy-authorization"      = "HASH"
    "cookie"                   = "HASH"
    "x-api-key"                = "HASH"
    "x-amz-security-token"     = "HASH"
    "x-auth-token"             = "HASH"
    "x-access-token"           = "HASH"
    "x-id-token"               = "HASH"
    "x-refresh-token"          = "HASH"
    "x-session-token"          = "HASH"
    "x-session-id"             = "HASH"
    "x-amzn-oidc-data"         = "HASH"
    "x-amzn-oidc-accesstoken"  = "HASH"
    "x-forwarded-access-token" = "HASH"

    # Substitute these, no need to hash for correlation.
    "x-forwarded-user"  = "SUBSTITUTION"
    "x-forwarded-email" = "SUBSTITUTION"
    "x-csrf-token"      = "SUBSTITUTION"
    "x-xsrf-token"      = "SUBSTITUTION"
  }

  validation {
    condition     = alltrue([for h in values(var.redacted_headers) : contains(["HASH", "SUBSTITUTION"], h)])
    error_message = "Each value must be either \"HASH\" or \"SUBSTITUTION\"."
  }
}

variable "request_policy" {
  type        = string
  description = "Managed request policy to associate with the distribution."
  default     = "AllViewer"

  validation {
    condition = contains([
      "AllViewer",
      "AllViewerAndCloudFrontHeaders-2022-06",
      "AllViewerExceptHostHeader",
      "CORS-CustomOrigin",
      "CORS-S3Origin",
      "Elemental-MediaTailor-PersonalizedManifests",
      "UserAgentRefererHeaders"
    ], var.request_policy)
    error_message = <<-EOT
      Invalid request policy. See
      https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-origin-request-policies.html
      EOT
  }
}

variable "s3_origin" {
  type = object({
    bucket_arn                  = string
    bucket_regional_domain_name = string
    default_root_object         = optional(string, null)
    service_path_pattern        = optional(string, "/api/*")
    cache = optional(object({
      min_ttl     = optional(number, 0)
      default_ttl = optional(number, 86400)
      max_ttl     = optional(number, 31536000)
    }), {})
  })
  description = <<-EOT
    Serve static content from a private S3 bucket using Origin Access Control.
    When set, S3 becomes the default origin and the service origin (ALB or
    custom domain), if configured, is routed at `service_path_pattern` with
    caching disabled. `cache` sets the TTLs, in seconds, for the S3 behavior.
    The bucket is not managed by this module; apply the
    `s3_bucket_policy_statement` output to the bucket's policy.
    EOT
  default     = null

  validation {
    condition = (var.s3_origin == null
      || (var.s3_origin.cache.min_ttl <= var.s3_origin.cache.default_ttl
      && var.s3_origin.cache.default_ttl <= var.s3_origin.cache.max_ttl)
    )
    error_message = "s3_origin.cache TTLs must satisfy min_ttl <= default_ttl <= max_ttl."
  }

  validation {
    condition     = var.s3_origin == null || startswith(var.s3_origin.service_path_pattern, "/")
    error_message = "s3_origin.service_path_pattern must start with \"/\"."
  }
}

variable "subdomain" {
  type        = string
  description = "Subdomain for the distribution. Defaults to the environment."
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to all resources."
  default     = {}
}

variable "upload_paths" {
  type = list(object({
    constraint = optional(string, "EXACTLY")
    path       = string
  }))
  description = "Paths to allow uploads to."
  default     = []
}

variable "upload_rules_capacity" {
  type        = number
  description = <<-EOT
    Capacity for the upload rules group. Attempts to determine the capacity if
    left empty.
    EOT
  default     = null
}

variable "use_custom_origin" {
  type        = bool
  description = <<-EOT
    Use a custom origin configuration instead of an ALB origin. When set to
    `true`, a custom origin is used and `origin_alb_arn` is not required; when
    set to `false`, an ALB is used and `origin_alb_arn` must be set.
    EOT
  default     = false
}

variable "redirect_paths" {
  type = list(object({
    path_pattern = string
    function_arn = string
  }))
  description = <<-EOT
    Ordered cache behaviors for path-based redirects. Each entry attaches a
    CloudFront function that performs the redirect for requests matching the
    given path pattern.
    EOT
  default     = []
}

variable "webhooks" {
  type = map(object({
    paths = list(object({
      constraint = optional(string, "EXACTLY")
      path       = string
    }))
    criteria = optional(list(object({
      type       = string
      constraint = optional(string, "")
      name       = optional(string, "")
      field      = string
      value      = string
    })), [])
    action = optional(string, "allow")
  }))
  description = "Webhook paths to allow."
  default     = {}
}

variable "webhooks_priority" {
  type        = number
  description = <<-EOT
    Priority for the webhooks rule group. By default, an attempt is made to
    place it before other rules that block traffic.
    EOT
  default     = null
}

variable "webhook_rules_capacity" {
  type        = number
  description = <<-EOT
    Capacity for the webhook rules group. Attempts to determine the capacity if
    left empty.
    EOT
  default     = null
}
