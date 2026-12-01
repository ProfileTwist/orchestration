variable "region" {
  type    = string
  default = "us-east-1"
}

variable "root_domain" {
  type    = string
  default = "liquorpilot.com"
}

# Provide via TF_VAR_shopify_client_id / _secret or a git-ignored *.auto.tfvars —
# never commit real values.
variable "shopify_client_id" {
  type      = string
  default   = ""
  sensitive = true
}
variable "shopify_client_secret" {
  type      = string
  default   = ""
  sensitive = true
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      ManagedBy   = "terraform"
      Project     = "shopify-consolidator"
      Environment = "prod"
    }
  }
}

data "aws_route53_zone" "root" {
  name = var.root_domain
}

# Neutral public domain for the Shopify connector (registered in Route 53).
variable "connector_root_domain" {
  type    = string
  default = "liquorecommerce.com"
}

data "aws_route53_zone" "connector" {
  name = var.connector_root_domain
}

module "app" {
  source = "../../modules/app"

  environment     = "prod"
  region          = var.region
  route53_zone_id = data.aws_route53_zone.root.zone_id
  app_domain      = "consolidator.${var.root_domain}"
  webhook_domain  = "webhooks.${var.root_domain}"

  connector_zone_id        = data.aws_route53_zone.connector.zone_id
  connector_domain         = "connect.${var.connector_root_domain}"
  connector_webhook_domain = "webhooks.${var.connector_root_domain}"
  connector_app_domain     = "app.${var.connector_root_domain}"
  connector_app_name       = "Liquor eCommerce"

  app_name          = "Liquor eCommerce"
  mail_domain       = var.connector_root_domain
  mail_zone_id      = data.aws_route53_zone.connector.zone_id
  mail_from_address = "no-reply@${var.connector_root_domain}"
  # Inbound privacy@/support@ via Mailgun (routes set in the Mailgun dashboard).
  mailgun_dkim_key  = "k=rsa; p=MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDxHFiCaqPiHoPvwaYgauUuxtBkE+vva53ydcjUM72/6M2euAhQAnjEus9fs/rnTzvA4BEOWeNevYYwJ3Xv9IdYVu6BEMuHreRrbtJRQBXLTxxGTv3z/B5aU2lZamYS12Ei1XcV5QI3vjmBRD4vVZcfdBxI0oOSJC41Bb8zvZxEMQIDAQAB"

  # read_all_orders is a protected scope: add it back once Shopify approves it
  # for the Liquor eCommerce app.
  shopify_scopes = "read_orders,read_shopify_payments_payouts,read_products,write_products,write_draft_orders"
  # App Store review: stores installed from the listing land in the "App Review Demo" partner.
  # Set back to 0 once the app is approved.
  shopify_unassigned_partner_id = 3
  # Prod still runs the custom "Liquor eCommerce Connect" app; change at switchover.
  shopify_app_name = "Liquor eCommerce Connect"

  db_instance_class    = "db.t4g.micro"
  db_multi_az          = false
  db_allocated_storage = 50

  api_cpu              = 1024
  api_memory           = 2048
  api_desired_count    = 2
  worker_desired_count = 2

  shopify_client_id     = var.shopify_client_id
  shopify_client_secret = var.shopify_client_secret
}

output "app_url" { value = module.app.app_url }
output "webhook_url" { value = module.app.webhook_url }
output "db_endpoint" { value = module.app.db_endpoint }
output "ecr_api_url" { value = module.app.ecr_api_url }
output "ecr_web_url" { value = module.app.ecr_web_url }
output "ecr_webhook_url" { value = module.app.ecr_webhook_url }
output "ecs_cluster" { value = module.app.ecs_cluster }
output "connector_url" { value = module.app.connector_url }
output "connector_redirect_uri" { value = module.app.connector_redirect_uri }
output "connector_webhook_url" { value = module.app.connector_webhook_url }
output "connector_dashboard_url" { value = module.app.connector_dashboard_url }
