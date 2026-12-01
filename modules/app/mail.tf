# --- Outbound email via Amazon SES (optional) ---
#
# When mail_domain is set, the domain is verified in SES with DKIM records in
# Route 53, the API's task role may send from it, and Laravel uses the SES
# mailer (sign-in codes etc.). Credentials come from the task role.

locals {
  mail_enabled = var.mail_domain != ""
}

resource "aws_sesv2_email_identity" "mail" {
  count          = local.mail_enabled ? 1 : 0
  email_identity = var.mail_domain
  tags           = local.tags
}

resource "aws_route53_record" "mail_dkim" {
  count   = local.mail_enabled ? 3 : 0
  zone_id = var.mail_zone_id
  name    = "${aws_sesv2_email_identity.mail[0].dkim_signing_attributes[0].tokens[count.index]}._domainkey.${var.mail_domain}"
  type    = "CNAME"
  ttl     = 600
  records = ["${aws_sesv2_email_identity.mail[0].dkim_signing_attributes[0].tokens[count.index]}.dkim.amazonses.com"]
}

# Basic SPF + DMARC so receivers trust mail from the domain.
resource "aws_route53_record" "mail_spf" {
  count   = local.mail_enabled ? 1 : 0
  zone_id = var.mail_zone_id
  name    = var.mail_domain
  type    = "TXT"
  ttl     = 600
  records = [local.mailgun_enabled ? "v=spf1 include:amazonses.com include:mailgun.org ~all" : "v=spf1 include:amazonses.com ~all"]
}

# --- Inbound email via Mailgun (optional) ---
#
# When mailgun_dkim_key is set, the domain's MX points at Mailgun, which
# forwards privacy@/support@ per routes configured in the Mailgun dashboard.
# The DKIM value is the public key Mailgun shows for the domain (not a secret).

locals {
  mailgun_enabled = local.mail_enabled && var.mailgun_dkim_key != ""
}

resource "aws_route53_record" "mailgun_mx" {
  count   = local.mailgun_enabled ? 1 : 0
  zone_id = var.mail_zone_id
  name    = var.mail_domain
  type    = "MX"
  ttl     = 600
  records = ["10 mxa.mailgun.org", "10 mxb.mailgun.org"]
}

resource "aws_route53_record" "mailgun_dkim" {
  count   = local.mailgun_enabled ? 1 : 0
  zone_id = var.mail_zone_id
  name    = "${var.mailgun_dkim_selector}._domainkey.${var.mail_domain}"
  type    = "TXT"
  ttl     = 600
  records = [var.mailgun_dkim_key]
}

resource "aws_route53_record" "mail_dmarc" {
  count   = local.mail_enabled ? 1 : 0
  zone_id = var.mail_zone_id
  name    = "_dmarc.${var.mail_domain}"
  type    = "TXT"
  ttl     = 600
  records = ["v=DMARC1; p=none;"]
}

resource "aws_iam_role_policy" "task_mail" {
  count = local.mail_enabled ? 1 : 0
  name  = "${local.name}-task-mail"
  role  = aws_iam_role.task.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ses:SendEmail", "ses:SendRawEmail"]
      Resource = "*"
      Condition = {
        StringEquals = { "ses:FromAddress" = var.mail_from_address }
      }
    }]
  })
}
