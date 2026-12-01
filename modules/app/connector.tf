# --- Public Shopify connector on a separate, neutral domain (optional) ---
#
# When connector_domain is set, the Shopify-facing endpoints are also served
# from that domain on the same ALB:
#   https://<connector_domain>/api/shopify/*   -> api   (OAuth start/callback)
#   https://<connector_domain>/                -> neutral landing page (app URL)
#   https://<connector_webhook_domain>/*       -> webhook receiver
# and the API advertises those URLs to Shopify (redirect URI + webhook address),
# so nothing a merchant or Shopify reviewer sees points at the root domain.

locals {
  connector_enabled = var.connector_domain != ""
  connector_dash    = local.connector_enabled && var.connector_app_domain != ""
  connector_hosts   = local.connector_enabled ? compact([var.connector_domain, var.connector_webhook_domain, var.connector_app_domain]) : []
}

resource "aws_acm_certificate" "connector" {
  count                     = local.connector_enabled ? 1 : 0
  domain_name               = var.connector_domain
  subject_alternative_names = [var.connector_webhook_domain]
  validation_method         = "DNS"
  lifecycle { create_before_destroy = true }
  tags = local.tags
}

resource "aws_route53_record" "connector_cert_validation" {
  for_each = local.connector_enabled ? {
    for dvo in aws_acm_certificate.connector[0].domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  } : {}
  zone_id = var.connector_zone_id
  name    = each.value.name
  type    = each.value.type
  records = [each.value.record]
  ttl     = 60
}

resource "aws_acm_certificate_validation" "connector" {
  count                   = local.connector_enabled ? 1 : 0
  certificate_arn         = aws_acm_certificate.connector[0].arn
  validation_record_fqdns = [for r in aws_route53_record.connector_cert_validation : r.fqdn]
}

# Extra SNI certificate on the existing HTTPS listener.
resource "aws_lb_listener_certificate" "connector" {
  count           = local.connector_enabled ? 1 : 0
  listener_arn    = aws_lb_listener.https.arn
  certificate_arn = aws_acm_certificate_validation.connector[0].certificate_arn
}

resource "aws_lb_listener_rule" "connector_api" {
  count        = local.connector_enabled ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 30
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
  condition {
    host_header { values = [var.connector_domain] }
  }
  condition {
    path_pattern { values = ["/api/shopify/*", "/up"] }
  }
}

# Separate certificate for the dashboard host, so adding it never replaces the
# connector certificate above.
resource "aws_acm_certificate" "connector_app" {
  count             = local.connector_dash ? 1 : 0
  domain_name       = var.connector_app_domain
  validation_method = "DNS"
  lifecycle { create_before_destroy = true }
  tags = local.tags
}

resource "aws_route53_record" "connector_app_cert_validation" {
  for_each = local.connector_dash ? {
    for dvo in aws_acm_certificate.connector_app[0].domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  } : {}
  zone_id = var.connector_zone_id
  name    = each.value.name
  type    = each.value.type
  records = [each.value.record]
  ttl     = 60
}

resource "aws_acm_certificate_validation" "connector_app" {
  count                   = local.connector_dash ? 1 : 0
  certificate_arn         = aws_acm_certificate.connector_app[0].arn
  validation_record_fqdns = [for r in aws_route53_record.connector_app_cert_validation : r.fqdn]
}

resource "aws_lb_listener_certificate" "connector_app" {
  count           = local.connector_dash ? 1 : 0
  listener_arn    = aws_lb_listener.https.arn
  certificate_arn = aws_acm_certificate_validation.connector_app[0].certificate_arn
}

# Dashboard host: /api/* -> api; everything else falls through to the
# listener's default action (the SPA).
resource "aws_lb_listener_rule" "connector_dashboard_api" {
  count        = local.connector_dash ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 35
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
  condition {
    host_header { values = [var.connector_app_domain] }
  }
  condition {
    path_pattern { values = ["/api/*", "/up"] }
  }
}

resource "aws_lb_listener_rule" "connector_webhook" {
  count        = local.connector_enabled ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 40
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.webhook.arn
  }
  condition {
    host_header { values = [var.connector_webhook_domain] }
  }
}

# The full privacy policy lives in the dashboard SPA (/privacy); keep the
# connector URL working for links that already point here.
resource "aws_lb_listener_rule" "connector_privacy" {
  count        = local.connector_enabled ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 45
  action {
    type = "redirect"
    redirect {
      host        = var.connector_app_domain
      path        = "/privacy"
      query       = ""
      status_code = "HTTP_301"
    }
  }
  condition {
    host_header { values = [var.connector_domain] }
  }
  condition {
    path_pattern { values = ["/privacy"] }
  }
}

# Anything else on the connector host (including the app URL Shopify opens from
# the merchant's admin) gets a small neutral page — never the internal portal.
resource "aws_lb_listener_rule" "connector_landing" {
  count        = local.connector_enabled ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 50
  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/html"
      status_code  = "200"
      message_body = "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>${var.connector_app_name}</title></head><body style=\"font-family:system-ui,sans-serif;max-width:560px;margin:15vh auto;padding:0 16px;color:#222\"><h1>${var.connector_app_name}</h1><p>Your store is connected. Orders, products and payouts sync automatically — there is nothing to configure here.</p></body></html>"
    }
  }
  condition {
    host_header { values = [var.connector_domain] }
  }
}

resource "aws_route53_record" "connector" {
  for_each = toset(local.connector_hosts)
  zone_id  = var.connector_zone_id
  name     = each.value
  type     = "A"
  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}

output "connector_url" {
  value = local.connector_enabled ? "https://${var.connector_domain}" : null
}
output "connector_redirect_uri" {
  value = local.connector_enabled ? "https://${var.connector_domain}/api/shopify/callback" : null
}
output "connector_dashboard_url" {
  value = local.connector_dash ? "https://${var.connector_app_domain}" : null
}
output "connector_webhook_url" {
  value = local.connector_enabled ? "https://${var.connector_webhook_domain}" : null
}
