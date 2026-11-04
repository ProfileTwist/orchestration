# SoloHer storefront (cloud/soloher, Next.js) on one small EC2 box:
#   soloher.liquorpilot.com -> Elastic IP -> Caddy (auto HTTPS via Let's Encrypt) -> Next.js container :3000
# Images live in ECR; ./deploy.sh builds, pushes, and restarts the container over SSM (no SSH keys).

variable "region" {
  type    = string
  default = "us-east-1"
}
variable "root_domain" {
  type    = string
  default = "liquorpilot.com"
}
variable "subdomain" {
  type    = string
  default = "soloher"
}
variable "instance_type" {
  type    = string
  default = "t4g.micro" # arm64; the image is built for linux/arm64
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { ManagedBy = "terraform", Project = "soloher", Environment = "prod" }
  }
}

locals {
  fqdn = "${var.subdomain}.${var.root_domain}"
  name = "soloher"
}

data "aws_route53_zone" "root" {
  name = var.root_domain
}

data "aws_vpc" "default" {
  default = true
}

data "aws_ssm_parameter" "al2023_arm" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

# --- Image registry ---
resource "aws_ecr_repository" "app" {
  name                 = local.name
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 10 images"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 10 }
      action       = { type = "expire" }
    }]
  })
}

# --- Instance role: pull from ECR + be managed by SSM ---
resource "aws_iam_role" "instance" {
  name = "${local.name}-instance"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "ecr" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_iam_instance_profile" "instance" {
  name = "${local.name}-instance"
  role = aws_iam_role.instance.name
}

# --- Network: public web only (no SSH; use SSM Session Manager) ---
resource "aws_security_group" "web" {
  name        = "${local.name}-web"
  description = "SoloHer web: HTTP/HTTPS in"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "web" {
  ami                    = data.aws_ssm_parameter.al2023_arm.value
  instance_type          = var.instance_type
  iam_instance_profile   = aws_iam_instance_profile.instance.name
  vpc_security_group_ids = [aws_security_group.web.id]

  metadata_options {
    http_tokens = "required" # IMDSv2
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  user_data = templatefile("${path.module}/user-data.sh.tftpl", {
    region   = var.region
    registry = split("/", aws_ecr_repository.app.repository_url)[0]
    image    = "${aws_ecr_repository.app.repository_url}:latest"
    fqdn     = local.fqdn
  })
  user_data_replace_on_change = true

  tags = { Name = local.name }

  lifecycle {
    ignore_changes = [ami] # don't replace the box every time AWS publishes a new AMI
  }
}

resource "aws_eip" "web" {
  instance = aws_instance.web.id
  domain   = "vpc"
}

resource "aws_route53_record" "web" {
  zone_id = data.aws_route53_zone.root.zone_id
  name    = local.fqdn
  type    = "A"
  ttl     = 300
  records = [aws_eip.web.public_ip]
}

output "url" { value = "https://${local.fqdn}" }
output "ecr_url" { value = aws_ecr_repository.app.repository_url }
output "instance_id" { value = aws_instance.web.id }
output "public_ip" { value = aws_eip.web.public_ip }
