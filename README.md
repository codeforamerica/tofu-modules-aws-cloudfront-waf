# CloudFront WAF Module

[![GitHub Release][badge-release]][latest-release]

This module creates a CloudFront [distribution] that passes traffic through a
Web Application Firewall (WAF) _without_ caching.

## Usage

Add this module to your `main.tf` (or appropriate) file and configure the inputs
to match your desired configuration. For example, to create a new distribution
`my-project.org`, you could use:

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project        = "my-project"
  environment    = "development"
  domain         = "my-project.org"
  log_bucket     = module.logging.bucket
  origin_alb_arn = module.web.load_balancer_arn
}
```

If you want to point the distribution at a custom origin, you can set
`use_custom_origin` to `true`. For example, to use the origin
`origin.development.my-project.org`, you can use the following:

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project           = "my-project"
  environment       = "development"
  domain            = "my-project.org"
  log_bucket        = module.logging.bucket
  use_custom_origin = true
}
```

Make sure you re-run `tofu init` after adding the module to your configuration.

```bash
tofu init
tofu plan
```

To update the source for this module, pass `-upgrade` to `tofu init`:

```bash
tofu init -upgrade
```

## Rules

The WAF is configured with the following managed rules groups. The priorities of
these rules are spaced out to allow for custom rules to be inserted between.

| Rule Group Name                                       | Priority | Description                                           |
|-------------------------------------------------------|----------|-------------------------------------------------------|
| [AWSManagedRulesAmazonIpReputationList][rules-ip-rep] | 200      | Protects against IP addresses with a poor reputation. |
| [AWSManagedRulesCommonRuleSet][rules-common]          | 300      | Protects against common threats.                      |
| [AWSManagedRulesKnownBadInputsRuleSet][rules-inputs]  | 400      | Protects against known bad inputs.                    |
| [AWSManagedRulesBotControlRuleSet][rules-bot-control] | 450      | (Optional, off by default) Protects against bots.     |
| [AWSManagedRulesSQLiRuleSet][rules-sqli]              | 500      | Protects against SQL injection attacks.               |

### Bot Control

The bot control rule set can be enabled as follows, at either TARGETED or COMMON inspection level:

```hcl
bot_control = {
  enable           = true
  inspection_level = "TARGETED"
}
```

By default, the rule group follows AWS's default version, which AWS changes over
time. To pin a static version instead, set `version`:

```hcl
bot_control = {
  enable           = true
  inspection_level = "TARGETED"
  version          = "Version_8.0"
}
```

Sub-rule names and default actions differ between versions, so review
`rule_actions` against the [changelog][rules-changelog] when changing versions.

By default, every Bot Control sub-rule uses AWS's built-in action (block for most
signals). To set a custom action per sub-rule instead (`allow`, `block`, `captcha`,
`challenge`, or `count`), use `rule_actions`. This is useful for gradually
rolling out bot control, e.g. by counting instead of blocking while you evaluate
false positives:

```hcl
bot_control = {
  enable           = true
  inspection_level = "TARGETED"

  rule_actions = {
    TGT_VolumetricIpTokenAbsent = "count"
    TGT_VolumetricSession       = "count"
    CategoryAdvertising         = "count"
  }
}
```

See the [AWS Bot Control rule groups documentation][rules-bot-control] for the full
list of sub-rule names available at each inspection level.

## SSL Certificates

By default, this module will use [AWS Certificate Manager][acm] (ACM) to manage
certificates for the distribution. It uses [Route 53][route53] to validate the
certificate.

If you require an [extended validation][evssl] (EV) or other specialized
certificate, you can [import your certificate][acm-import] into ACM the
appropriate `project` and `environment` tags, and set the `certificate_imported`
variable to `true`.

> [!IMPORTANT]
> If you have more than one imported certificate that matches the search
> criteria, the most recent certificate will be used.

If your imported certificate uses a different domain than your distribution
(e.g. your certificate does not include the subdomain), you can specify the
`certificate_domain` variable to match the certificate's domain.

For example, to use an imported certificate for `my-project.org` with a
distribution at `www.my-project.org`, you could use the following:

> [!NOTE]
> In this case, when the certificate was imported, the `project` tag would have
> been set to `my-project` and the `environment` tag would have been set to
> `development`.

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project     = "my-project"
  environment = "development"
  domain      = "my-project.org"
  subdomain   = "www"
  log_bucket  = module.logging.bucket

  certificate_imported = true
  certificate_domain   = "my-project.org"
}
```

## Capacity

AWS measures the capacity of a WAF and it's rules in [Web ACL Capacity
Units][wcus] (WCU). A Web ACL can not contain more rules than it has capacity
for. Further, when we create a rule group, that rule group must have a capacity
less than or equal to the capacity of the rules within it.

When creating a rule group, such as for [uploads][upload_paths] and [webhooks],
this module will attempt to determine an appropriate capacity. This is not
always accurate and can lead to errors when applying the configuration if the
number is too low.

> [!TIP]
> If you encounter a capacity error during apply, such as the following:
>
> > WAFInvalidParameterException: Error reason: You exceeded the capacity limit
> > for a rule group or web ACL.
>
> this is a good indication that you may need to set the capacity manually. At
> the end of this message you should see something like:
>
> > field: RULE_GROUP, parameter: **92**
>
> In this case, the minimum capacity for the rule group should be `92`.

In order to override the capacity for a rule group, you can specify the WCUs
through an appropriate variable. For example, to set the capacity for the
`webhooks` rule group to `100`, you could use:

```hcl
webhooks_priority = 100
```

## Inputs

| Name                     | Description                                                                                                                                                                                                         | Type           | Default           | Required    |
|--------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------|-------------------|-------------|
| domain                   | Primary domain for the distribution. The hosted zone for this domain should be in the same account.                                                                                                                 | `string`       | n/a               | yes         |
| log_bucket               | Domain name of the S3 bucket to send logs to.                                                                                                                                                                       | `string`       | n/a               | yes         |
| log_group                | CloudWatch log group to send WAF logs to.                                                                                                                                                                           | `string`       | n/a               | yes         |
| project                  | Project that these resources are supporting.                                                                                                                                                                        | `string`       | n/a               | yes         |
| origin_alb_arn           | ARN of the Application Load Balancer this deployment will point to. Required unless `use_custom_origin` is `true` or `s3_origin` is set.                                                                            | `string`       | n/a               | conditional |
| certificate_domain       | Domain for the imported certificate, if different from the endpoint. Used in conjunction with `certificate_imported`.                                                                                               | `string`       | `null`            | no          |
| certificate_imported     | Whether the certificate is imported or managed by ACM.                                                                                                                                                              | `bool`         | `false`           | no          |
| certificate_sans         | Additional ACM subject alternative names such as `["*.example.org"]` for hostnames beyond the primary FQDN. Duplicates of the primary name are ignored. Only used when `certificate_imported` is `false`.           | `list(string)` | `[]`              | no          |
| [cors]                   | CORS configuration for the default cache behavior, applied with a custom response headers policy. Replaces the managed `SimpleCORS` policy when set.                                                                | `object`       | `null`            | no          |
| [custom_headers]         | Custom headers to send to the origin.                                                                                                                                                                               | `map(string)`  | `{}`              | no          |
| environment              | The environment for the deployment.                                                                                                                                                                                 | `string`       | `"development"`   | no          |
| extra_aliases            | Additional CloudFront alternate domain names beyond the primary FQDN, such as `["*.example.org"]`. Must be covered by the viewer certificate.                                                                       | `list(string)` | `[]`              | no          |
| hosted_zone_id           | ID of the hosted zone for the domain, leave empty to have this module look it up.                                                                                                                                   | `string`       | `null`            | no          |
| [ip_set_rules]           | Custom IP Set rules for the WAF                                                                                                                                                                                     | `map(object)`  | `{}`              | no          |
| redacted_headers         | Headers to redact from logs. Keys are the header names, and values are the action to take. Valid actions are `"HASH"` and `"SUBSTITUTION"`.                                                                         | `map(string)`  | `{sane defaults}` | no          |
| [rate_limit_rules]       | Rate limiting configuration for the WAF.                                                                                                                                                                            | `map(object)`  | `{}`              | no          |
| [redirect_paths]         | Ordered cache behaviors for path-based redirects. Each entry attaches a CloudFront function that performs the redirect for requests matching the given path pattern.                                                | `list(object)` | `[]`              | no          |
| origin_domain            | Optional custom origin domain to point to. Defaults to `origin.subdomain.domain`. Only used if `use_custom_origin` is set to `true`.                                                                                | `string`       | n/a               | no          |
| passive                  | Enable passive mode for the WAF, counting all requests rather than blocking.                                                                                                                                        | `bool`         | `false`           | no          |
| request_policy           | Managed request policy to associate with the distribution. See the [managed policies][managed-policies] for valid values.                                                                                           | `string`       | `"AllViewer"`     | no          |
| subdomain                | Subdomain for the distribution. Defaults to the environment.                                                                                                                                                        | `string`       | n/a               | no          |
| tags                     | Optional tags to be applied to all resources.                                                                                                                                                                       | `map(string)`  | `{}`              | no          |
| [s3_origin]              | Serve static content from a private S3 bucket using Origin Access Control. S3 becomes the default origin, and any service origin is routed at a path pattern.                                                       | `object`       | `null`            | no          |
| [upload_paths]           | Optional paths to allow uploads to.                                                                                                                                                                                 | `list(object)` | `[]`              | no          |
| upload_rules_capacity    | Capacity for the upload rules group. Attempts to determine the capacity if left empty.                                                                                                                              | `number`       | `null`            | no          |
| use_custom_origin        | Use a custom origin configuration instead of an ALB origin. When set to `true`, a custom origin is used and `origin_alb_arn` is not required; when set to `false`, an ALB is used and `origin_alb_arn` must be set. | `bool`         | `false`           | no          |
| [webhooks]               | Optional map of webhooks that should be allowed through the WAF.                                                                                                                                                    | `map(object)`  | `{}`              | no          |
| webhooks_priority        | Priority for the webhooks rule group. By default, an attempt is made to place it before other rules that block traffic.                                                                                             | `number`       | `null`            | no          |
| webhook_rules_capacity   | Capacity for the webhook rules group. Attempts to determine the capacity if left empty.                                                                                                                             | `number`       | `null`            | no          |
| minimum_protocol_version | Minimum CloudWatch TLS security policy. Defaults to `"TLSv1.2_2025"`.                                                                                                                                               | `string`       | `"TLSv1.2_2025"`  | no          |

### custom_headers

> [!NOTE]
> Some headers can not be added to the request. These mostly represent common
> headers and those reserved for specific use cases, such as `Content-Length`
> and `X-Amz-*`. The full list of restricted headers can be found in the
> [CloudFront documentation][cloudfront-headers].

You can add custom headers to the request before passing it on to the origin.
Simply specify the headers you want to add in a map. For example:

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project     = "my-project"
  environment = "development"
  domain      = "my-project.org"
  log_bucket  = module.logging.bucket

  custom_headers = {
    x-custom-header = "my-custom-value"
    x-origin-token  = "my-origin-token"
  }
}
```

### ip_set_rules

To allow or deny traffic based on IP address, you can specify a map of [IP set
rules][ip-rules] to create. You will need to create the IP set in your
configuration, and provide the ARN of the resource. An IP set can be created
with the [`wafv2_ip_set`][wafv2_ip_set] resource.

For example:

```hcl
resource "aws_wafv2_ip_set" "security_scanners" {
  name               = "my-project-staging-security-scanners"
  description        = "Security scanners that are allowed to access the site."
  scope              = "CLOUDFRONT"
  ip_address_version = "IPV4"
  addresses = [
    "1.2.3.4/32",
    "5.6.7.8/32"
  ]
}

module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project     = "my-project"
  environment = "staging"
  domain      = "my-project.org"
  log_bucket  = module.logging.bucket

  ip_set_rules = {
    scanners = {
      name     = "my-project-staging-security-scanners"
      priority = 0
      action   = "allow"
      arn      = aws_wafv2_ip_set.security_scanners.arn
    }
  }
}
```

| Name     | Description                                                                 | Type     | Default   | Required |
|----------|-----------------------------------------------------------------------------|----------|-----------|----------|
| action   | The action to perform.                                                      | `string` | `"allow"` | no       |
| arn      | ARN of the IP set to match on.                                              | `string` | n/a       | yes      |
| name     | Name for this rule. Defaults to `${project}-${environment}-ip-${rule.key}`. | `string` | `null`    | no       |
| priority | Rule priority. Defaults to the rule's position in the map.                  | `number` | `null`    | no       |

### rate_limit_rules

To rate limit traffic based on IP address, you can specify a map of rate limit
rules to create. The rate limit rules are applied in the order they are defined,
or though the `priority` field.

> [!NOTE]
> Rate limit rules are added after all IP set rules by default. Use `priority`
> to order your rules if you need more control.

For example, to rate limit requests to 300 over a 5-minute period:

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project     = "my-project"
  environment = "staging"
  domain      = "my-project.org"
  log_bucket  = module.logging.bucket

  rate_limit_rules = {
    limit = {
      name   = "my-project-staging-rate-limit"
      action = "block"
      limit  = 500
      window = 500
    }
  }
}
```

| Name     | Description                                                                             | Type     | Default   | Required |
|----------|-----------------------------------------------------------------------------------------|----------|-----------|----------|
| action   | The action to perform.                                                                  | `string` | `"block"` | no       |
| name     | Name for this rule. Defaults to `${project}-${environment}-rate-${rule.key}`.           | `string` | `null`    | no       |
| limit    | The number of requests allowed within the window. Minimum value of 10.                  | `number` | `10`      | no       |
| priority | Rule priority. Defaults to the rule's position in the map + the number of IP set rules. | `number` | `null`    | no       |
| window   | Number of seconds to limit requests in. Options are: 60, 120, 300, 600                  | `number` | `60`      | no       |

### redirect_paths

To redirect traffic from a specific path to another URL, you can specify a list
of path-based redirect behaviors. Each entry creates an [ordered cache
behavior][ordered-behaviors] that fires a CloudFront function before the request
reaches the origin.

> [!TIP]
> Use the [`tofu-modules-aws-cloudfront-redirect`][cloudfront-redirect] module
> with `create_distribution = false` to create the CloudFront function, then
> pass the `function_arn` output here.

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.3.0"

  project     = "my-project"
  environment = "staging"
  domain      = "my-project.org"
  log_bucket  = module.logging.bucket

  redirect_paths = [
    {
      path_pattern = "/old-path*"
      function_arn = module.redirect.function_arn
    }
  ]
}
```

| Name         | Description                                                                    | Type     | Default | Required |
|--------------|--------------------------------------------------------------------------------|----------|---------|----------|
| path_pattern | CloudFront path pattern to match (e.g. `/old-path*`).                          | `string` | n/a     | yes      |
| function_arn | ARN of the CloudFront function to fire on `viewer-request` for matching paths. | `string` | n/a     | yes      |

### s3_origin

To serve static content, such as a compiled frontend, from a private S3 bucket,
set `s3_origin`. The module creates an [Origin Access Control][oac] and a cache
policy, and makes S3 the default origin. If you also provide an origin ALB (or
a custom origin), it is routed at `service_path_pattern` (default `/api/*`) with
caching disabled. Omit the ALB for an S3-only distribution.

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.9.0"

  project        = "my-project"
  environment    = "staging"
  domain         = "my-project.org"
  log_bucket     = module.logging.bucket
  log_group      = module.logging.log_group
  origin_alb_arn = aws_lb.service.arn

  s3_origin = {
    bucket_arn                  = aws_s3_bucket.ui.arn
    bucket_regional_domain_name = aws_s3_bucket.ui.bucket_regional_domain_name
    default_root_object         = "index.html"

    cache = {
      default_ttl = 3600
    }
  }
}
```

The module does not manage your bucket. Add the `s3_bucket_policy_statement`
output to the bucket's policy so CloudFront can read objects:

```hcl
resource "aws_s3_bucket_policy" "ui" {
  bucket = aws_s3_bucket.ui.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [module.cloudfront_waf.s3_bucket_policy_statement]
  })
}
```

> [!NOTE]
> If the bucket is encrypted with a customer managed KMS key, the key policy
> must also allow the `cloudfront.amazonaws.com` service principal to
> `kms:Decrypt`, scoped to the `distribution_arn` output.

| Name                        | Description                                                                                              | Type     | Default    | Required |
|-----------------------------|----------------------------------------------------------------------------------------------------------|----------|------------|----------|
| bucket_arn                  | ARN of the S3 bucket.                                                                                    | `string` | n/a        | yes      |
| bucket_regional_domain_name | Regional domain name of the S3 bucket.                                                                   | `string` | n/a        | yes      |
| default_root_object         | Object to serve for requests to the root of the distribution, such as `index.html`.                      | `string` | `null`     | no       |
| service_path_pattern        | Path pattern routed to the service origin when one is configured.                                        | `string` | `"/api/*"` | no       |
| cache                       | TTLs, in seconds, for the S3 behavior: `min_ttl` (`0`), `default_ttl` (`86400`), `max_ttl` (`31536000`). | `object` | `{}`       | no       |

### cors

By default, the module applies the managed `SimpleCORS` response headers policy.
To control CORS yourself, set `cors`. The module creates a custom response
headers policy for the default cache behavior. When used with `s3_origin`,
`Origin` is added to the cache key and preflight (`OPTIONS`) requests are
allowed, so each origin receives its own CORS headers.

```hcl
cors = {
  allow_origins  = ["https://app.example.org"]
  allow_methods  = ["GET", "HEAD"]
  expose_headers = ["ETag"]
  max_age        = 3600
}
```

| Name              | Description                                                                                            | Type           | Default           | Required |
|-------------------|--------------------------------------------------------------------------------------------------------|----------------|-------------------|----------|
| allow_origins     | Origins allowed to make cross-origin requests. May include `"*"` unless `allow_credentials` is `true`. | `list(string)` | n/a               | yes      |
| allow_methods     | Allowed methods: `GET`, `HEAD`, `OPTIONS`, `PUT`, `POST`, `PATCH`, `DELETE`, or `ALL`.                 | `list(string)` | `["GET", "HEAD"]` | no       |
| allow_headers     | Allowed request headers.                                                                               | `list(string)` | `["*"]`           | no       |
| expose_headers    | Response headers exposed to the browser.                                                               | `list(string)` | `[]`              | no       |
| max_age           | How long, in seconds, browsers may cache preflight results.                                            | `number`       | `600`             | no       |
| allow_credentials | Whether to allow credentials (cookies, authorization headers).                                         | `bool`         | `false`           | no       |
| origin_override   | Whether these headers replace CORS headers sent by the origin.                                         | `bool`         | `true`            | no       |

### upload_paths

The [AWSManagedRulesCommonRuleSet][rules-common] rule group, by default, will
block requests over 8KB in size, via the `SizeRestrictions_BODY` rule.
Additionally, [random characters in the file metadata][file-false-positives] can
trigger the `CrossSiteScripting_BODY` and `SQLi_BODY` rules. We can override
this to exclude certain paths that are used for file uploads.

The new rule created by this override will be given the priority of `550`, to
ensure it comes after the common and SQLi rule sets.

> [!NOTE]
> The `constraint` field defines how the path is matched. Valid values are:
> `EXACTLY`, `STARTS_WITH`, `ENDS_WITH`, `CONTAINS`, `CONTAINS_WORD`.
>
> For more information on how these are applied, see the [AWS
> documentation][constraints].

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project     = "my-project"
  environment = "staging"
  domain      = "my-project.org"
  log_bucket  = module.logging.bucket

  upload_paths = [
    {
      constraint = "ENDS_WITH"
      path       = "/documents"
    },
    {
      constraint = "EXACTLY"
      path       = "/upload"
    }
  ]
}
```

### webhooks

> [!CAUTION]
> The WAF is only able to verify these request at a surface level. It is not
> a replacement for proper input validation and security practices in your
> application.

If your application has webhooks, the external services that call them may be
rate limited or otherwise blocked by the WAF. To avoid this, you can specify a
map of webhooks that should be allowed through the WAF.

For each webhook, you can specify the paths that should be exempt from the WAF.
Rather than simply allowing all request to these paths, you can specify a set of
conditions that must be met for the request to be allowed through.

> [!NOTE]
> Requests to webhooks paths _are not blocked_ if they fail to meet the criteria
> for the webhook. Rather, they continue to be evaluated by the remaining rules
> as normal.

```hcl
module "cloudfront_waf" {
  source = "github.com/codeforamerica/tofu-modules-aws-cloudfront-waf?ref=2.0.0"

  project     = "my-project"
  environment = "staging"
  domain      = "my-project.org"
  log_bucket  = module.logging.bucket

  webhooks = {
    twilio = {
      paths = [
        {
          constraint = "EXACTLY"
          path       = "/incoming_text_messages"
        },
        {
          constraint = "STARTS_WITH"
          path       = "/outgoing_text_messages/"
        }
      ]
      # Make sure the `x-twilio-signature` header is present and not empty.
      criteria = [
        {
          type       = "size"
          constraint = "GT"
          field      = "header"
          name       = "x-twilio-signature"
          value      = "0"
        }
      ]
      action = "allow"
    }
  }
}
```

The webhooks should be keyed by the service or function that they are associated
with. One or more `paths` are required for each webhook, and each path can
include a different `constraint` (see [upload_paths] for more information on
path matching).

For each webhook, you can optionally specify one or more `criteria` that must be
met for the request to be allowed. This can be used to check for specific
headers, query parameters, or other request attributes that are expected for a
valid request. If no criteria are specified, any requests matching the paths
will be allowed through.

| Name                          | Description                                                                                            | Type           | Default   | Required |
|-------------------------------|--------------------------------------------------------------------------------------------------------|----------------|-----------|----------|
| [paths][webhooks.paths]       | The webhook paths for the service or function.                                                         | `list(object)` | n/a       | yes      |
| action                        | The action to apply to requests matching the criteria. Valid values are `allow`, `block`, and `count`. | `string`       | `"allow"` | no       |
| [criteria][webhooks.criteria] | Constraint to apply when testing for the path                                                          | `list(object)` | `[]`      | no       |

#### criteria

| Name       | Description                                                                                                                                                              | Type     | Default | Required  |
|------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------|---------|-----------|
| field      | The field to apply the constraint to. Supported values are `header`, and `uri`.                                                                                          | `string` | n/a     | yes       |
| type       | The type of statement for this criteria. Supported values are `byte` and `size`.                                                                                         | `string` | n/a     | yes       |
| value      | The comparison value for the constraint.                                                                                                                                 | `string` | n/a     | yes       |
| constraint | The constraint to apply within the rule. The actual value will be dependent on the `type`. Examples include `STARTS_WITH` for a `byte` statment or `GE` (>=) for `size`. | `string` | `""`    | no        |
| name       | The name of the header to use when `field` is set to `header`.                                                                                                           | `string` | `""`    | dependant |

#### paths

| Name       | Description                                                                                                                              | Type     | Default     | Required |
|------------|------------------------------------------------------------------------------------------------------------------------------------------|----------|-------------|----------|
| path       | The path to match.                                                                                                                       | `string` | n/a         | yes      |
| constraint | The constraint to apply when matching the path. Supported values are `EXACTLY`, `STARTS_WITH`, `ENDS_WITH`, `CONTAINS`, `CONTAINS_WORD`. | `string` | `"EXACTLY"` | no       |

## Outputs

| Name                        | Description                                                                                        |
|-----------------------------|----------------------------------------------------------------------------------------------------|
| application_integration_url | URL for the AWS WAF application integration SDK (CAPTCHA/Challenge JavaScript API) for token minting. |
| distribution_arn            | CloudFront distribution ARN, for granting the distribution access to other resources such as a KMS key. |
| distribution_domain_name    | CloudFront distribution domain name.                                                               |
| distribution_hosted_zone_id | Route53 hosted zone ID for CloudFront alias records.                                               |
| distribution_id             | CloudFront distribution ID.                                                                        |
| s3_bucket_policy_statement  | Bucket policy statement allowing the distribution to read the S3 origin. `null` without `s3_origin`. |

[acm]: https://aws.amazon.com/certificate-manager/

[acm-import]: https://docs.aws.amazon.com/acm/latest/userguide/import-certificate.html

[badge-release]: https://img.shields.io/github/v/release/codeforamerica/tofu-modules-aws-cloudfront-waf?logo=github&label=Latest%20Release

[cloudfront-headers]: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/add-origin-custom-headers.html#add-origin-custom-headers-denylist

[cors]: #cors

[constraints]: https://docs.aws.amazon.com/waf/latest/APIReference/API_ByteMatchStatement.html

[custom_headers]: #custom_headers

[distribution]: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/distribution-working-with.html

[evssl]: https://cabforum.org/working-groups/server/extended-validation/about/

[file-false-positives]: https://repost.aws/knowledge-center/waf-upload-blocked-files

[ip-rules]: https://docs.aws.amazon.com/waf/latest/developerguide/waf-rule-statement-type-ipset-match.html

[ip_set_rules]: #ip_set_rules

[oac]: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html

[latest-release]: https://github.com/codeforamerica/tofu-modules-aws-cloudfront-waf/releases/latest

[managed-policies]: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-origin-request-policies.html

[cloudfront-redirect]: https://github.com/codeforamerica/tofu-modules-aws-cloudfront-redirect

[ordered-behaviors]: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/distribution-web-values-specify.html#DownloadDistValuesPathPattern

[rate_limit_rules]: #rate_limit_rules

[redirect_paths]: #redirect_paths

[route53]: https://aws.amazon.com/route53/

[rules-common]: https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups-baseline.html#aws-managed-rule-groups-baseline-crs

[rules-inputs]: https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups-baseline.html#aws-managed-rule-groups-baseline-known-bad-inputs

[rules-ip-rep]: https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups-ip-rep.html#aws-managed-rule-groups-ip-rep-amazon

[rules-bot-control]: https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups-bot-control.html

[rules-changelog]: https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups-changelog.html

[rules-sqli]: https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups-use-case.html#aws-managed-rule-groups-use-case-sql-db

[s3_origin]: #s3_origin

[upload_paths]: #upload_paths

[wafv2_ip_set]: https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_ip_set

[wcus]: https://docs.aws.amazon.com/waf/latest/developerguide/limits.html

[webhooks]: #webhooks

[webhooks.paths]: #paths

[webhooks.criteria]: #criteria
