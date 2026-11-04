terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.60" }
  }

  # Same state bucket as the consolidator, separate key: this stack is independent.
  backend "s3" {
    bucket       = "prod-liquor-pilot-terraform-state-670880417033-us-east-1"
    key          = "soloher/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
    encrypt      = true
  }
}
