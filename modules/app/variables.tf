variable "environment" {
  description = "Environment name (qa | prod). Used as a resource name prefix."
  type        = string
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "name_prefix" {
  description = "Base name for resources, e.g. lp-consolidator."
  type        = string
  default     = "lp-consolidator"
}

# --- Networking ---
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "az_count" {
  type    = number
  default = 2
}

# --- DNS / TLS ---
variable "route53_zone_id" {
  description = "Hosted zone ID for the root domain (e.g. liquorpilot.com)."
  type        = string
}

variable "app_domain" {
  description = "Full domain for the dashboard/API ALB, e.g. qa-consolidator.liquorpilot.com."
  type        = string
}

variable "webhook_domain" {
  description = "Full domain for the inbound webhook service, e.g. qa-webhooks.liquorpilot.com."
  type        = string
}

# --- Outbound email (see mail.tf). Empty mail_domain = mail goes to the log. ---
variable "mail_domain" {
  type    = string
  default = ""
}
variable "mail_zone_id" {
  type    = string
  default = ""
}
variable "mail_from_address" {
  type    = string
  default = ""
}
variable "app_name" {
  description = "Laravel APP_NAME (shown in emails)."
  type        = string
  default     = "Shopify Consolidator"
}

variable "shopify_scopes" {
  description = "Comma-separated Shopify OAuth scopes the API requests when a store connects."
  type        = string
  default     = "read_orders,read_all_orders,read_shopify_payments_payouts,read_products,write_products,write_draft_orders"
}

# --- Optional public Shopify connector domain (see connector.tf) ---
variable "connector_domain" {
  description = "Host serving the Shopify OAuth endpoints + app URL (e.g. connect.example.com). Empty = disabled."
  type        = string
  default     = ""
}

variable "connector_webhook_domain" {
  description = "Host receiving Shopify webhooks when connector_domain is set (e.g. webhooks.example.com)."
  type        = string
  default     = ""
}

variable "connector_app_domain" {
  description = "Optional dashboard host on the connector domain (e.g. app.example.com). Becomes the app/frontend URL."
  type        = string
  default     = ""
}

variable "connector_zone_id" {
  description = "Route 53 hosted zone ID for the connector domain."
  type        = string
  default     = ""
}

variable "connector_app_name" {
  description = "Public app name shown on the connector landing page."
  type        = string
  default     = "Shopify Connector"
}

# --- Database ---
variable "db_instance_class" {
  type    = string
  default = "db.t4g.small"
}

variable "db_allocated_storage" {
  type    = number
  default = 20
}

variable "db_multi_az" {
  type    = bool
  default = false
}

variable "db_name" {
  type    = string
  default = "consolidator"
}

variable "db_username" {
  type    = string
  default = "consolidator"
}

# --- Container images (pushed to the ECR repos created here) ---
variable "api_image_tag" {
  type    = string
  default = "latest"
}

variable "webhook_image_tag" {
  type    = string
  default = "latest"
}

# --- Service sizing ---
variable "api_cpu" {
  type    = number
  default = 512
}
variable "api_memory" {
  type    = number
  default = 1024
}
variable "api_desired_count" {
  type    = number
  default = 1
}
variable "worker_desired_count" {
  type    = number
  default = 1
}

# --- App secrets (set per-env; stored in Secrets Manager, never in state as plaintext when possible) ---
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

variable "tags" {
  type    = map(string)
  default = {}
}

variable "shopify_unassigned_partner_id" {
  description = "Partner that stores installed straight from Shopify are attached to (the demo partner during App Store review); 0 = none"
  type        = number
  default     = 0
}
variable "mailgun_dkim_key" {
  description = "Mailgun DKIM TXT value for mail_domain (enables Mailgun MX/DKIM/SPF when set)"
  type        = string
  default     = ""
}
variable "mailgun_dkim_selector" {
  type    = string
  default = "mailo"
}
variable "shopify_app_name" {
  description = "Display name of the main Shopify app (the one whose credentials are SHOPIFY_APP_CLIENT_*)"
  type        = string
  default     = "Liquor Ecommerce Connector"
}
