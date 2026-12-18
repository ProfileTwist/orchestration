# Custom domain for the storefront (e.g. soloherbox.com + www.soloherbox.com), on top of
# soloher.liquorpilot.com. That domain's DNS is NOT in our Route 53, so this goes in two applies:
#
#   1. Set custom_domains (and leave custom_domains_validated = false). Apply.
#      -> creates the ACM cert and prints custom_domain_validation_records.
#      Add those CNAMEs at the domain's DNS provider (Cloudflare: "DNS only"). Keep them forever,
#      ACM needs them to auto-renew.
#   2. Once the cert shows "Issued" in ACM, set custom_domains_validated = true. Apply.
#      -> attaches the cert to the gatekeeper HTTPS listener and adds the hosts to the listener rule.
#      Then point the domain at us (records in custom_domain_dns_records) and rebuild the app with
#      NEXT_PUBLIC_SITE_URL set to the new domain.
#
# With custom_domains = [] (the default) none of this exists.

variable "custom_domains" {
  description = "Extra hostnames to serve, first one is the cert's main name, e.g. [\"soloherbox.com\", \"www.soloherbox.com\"]"
  type        = list(string)
  # DNS for soloherbox.com is at GoDaddy; the bare domain already forwards to www there.
  default = ["www.soloherbox.com"]

  validation {
    # The listener rule's host_header holds at most 5 values, one is soloher.liquorpilot.com
    condition     = length(var.custom_domains) <= 4
    error_message = "At most 4 custom domains (ALB host_header limit is 5 values per rule)."
  }
}

variable "custom_domains_validated" {
  description = "Set to true after the ACM validation CNAMEs are in place and the cert is Issued"
  type        = bool
  default     = true # www.soloherbox.com validation CNAME added at GoDaddy 2026-12-18
}

locals {
  custom_cert   = length(var.custom_domains) > 0
  custom_active = local.custom_cert && var.custom_domains_validated
  # Hostnames the listener rule sends to the app
  serve_hosts = concat([local.fqdn], local.custom_active ? var.custom_domains : [])
}

resource "aws_acm_certificate" "custom" {
  count                     = local.custom_cert ? 1 : 0
  domain_name               = var.custom_domains[0]
  subject_alternative_names = slice(var.custom_domains, 1, length(var.custom_domains))
  validation_method         = "DNS"
  lifecycle {
    create_before_destroy = true
  }
  tags = { Name = "${local.name}-custom-domain" }
}

# Waits until ACM sees the CNAMEs (only reached in step 2, so the apply doesn't hang)
resource "aws_acm_certificate_validation" "custom" {
  count           = local.custom_active ? 1 : 0
  certificate_arn = aws_acm_certificate.custom[0].arn
}

resource "aws_lb_listener_certificate" "custom" {
  count           = local.custom_active ? 1 : 0
  listener_arn    = data.aws_lb_listener.https.arn
  certificate_arn = aws_acm_certificate_validation.custom[0].certificate_arn
}

output "custom_domain_validation_records" {
  description = "Step 1: add these CNAMEs at the custom domain's DNS provider"
  value = local.custom_cert ? [
    for dvo in aws_acm_certificate.custom[0].domain_validation_options : {
      domain = dvo.domain_name
      type   = dvo.resource_record_type
      name   = dvo.resource_record_name
      value  = dvo.resource_record_value
    }
  ] : []
}

output "custom_domain_dns_records" {
  description = "Step 2: point each custom domain here (bare domain needs ALIAS/ANAME/flattened CNAME)"
  value = [
    for d in var.custom_domains : { domain = d, type = "CNAME (or ALIAS for a bare domain)", value = local.fqdn }
  ]
}
