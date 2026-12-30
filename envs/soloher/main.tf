# SoloHer storefront (SoloHer's own repo keephopealive/soloher, nginx container; see upstream/) on ECS Fargate, behind LiquorPilot's existing
# "gatekeeper" ALB like the other stores:
#   soloher.liquorpilot.com -> gatekeeper (HTTPS, ACM cert) --host rule--> Fargate task :3000
# Gatekeeper itself is not managed here: this stack only adds a cert, a host rule and a target group to it.
# Cheapest setup: one 0.25 vCPU / 0.5 GB ARM task in the default VPC's public subnets (public IP, no NAT).
# ./deploy.sh builds the image, pushes it to ECR and rolls the service.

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
variable "gatekeeper_alb_name" {
  type    = string
  default = "gatekeeper"
}
variable "listener_rule_priority" {
  type    = number
  default = 100
}
variable "task_cpu" {
  type    = number
  default = 256 # 0.25 vCPU, smallest Fargate size
}
variable "task_memory" {
  type    = number
  default = 512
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

data "aws_lb" "gatekeeper" {
  name = var.gatekeeper_alb_name
}

data "aws_lb_listener" "https" {
  load_balancer_arn = data.aws_lb.gatekeeper.arn
  port              = 443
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

# --- Task execution role: pull from ECR, write logs ---
resource "aws_iam_role" "execution" {
  name = "${local.name}-ecs-execution"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# --- Network: only gatekeeper may reach the app ---
resource "aws_security_group" "web" {
  name_prefix = "${local.name}-app-"
  description = "SoloHer web: app port from gatekeeper ALB only"
  vpc_id      = data.aws_lb.gatekeeper.vpc_id

  ingress {
    description     = "Next.js from gatekeeper"
    from_port       = 3000
    to_port         = 3000
    protocol        = "tcp"
    security_groups = tolist(data.aws_lb.gatekeeper.security_groups)
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

# --- ECS ---
resource "aws_ecs_cluster" "this" {
  name = local.name
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${local.name}"
  retention_in_days = 7
}

resource "aws_ecs_task_definition" "app" {
  family                   = local.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.task_cpu
  memory                   = var.task_memory
  execution_role_arn       = aws_iam_role.execution.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64" # cheaper than x86; deploy.sh builds linux/arm64
  }

  container_definitions = jsonencode([{
    name         = "app"
    image        = "${aws_ecr_repository.app.repository_url}:latest"
    essential    = true
    portMappings = [{ containerPort = 3000, protocol = "tcp" }]
    # Runtime settings for the LiquorPilot hookup go here (LIQUORPILOT_API_URL; the key via secrets).
    environment = []
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.app.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "app"
      }
    }
  }])
}

resource "aws_ecs_service" "app" {
  name            = local.name
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  # One task: let the new one start before the old one stops during deploys
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  network_configuration {
    subnets          = tolist(data.aws_lb.gatekeeper.subnets) # only AZs gatekeeper serves
    security_groups  = [aws_security_group.web.id]
    assign_public_ip = true # needed to pull from ECR without a NAT gateway
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.web.arn
    container_name   = "app"
    container_port   = 3000
  }

  wait_for_steady_state = true
  depends_on            = [aws_lb_listener_rule.web]
}

# --- Gatekeeper: certificate, target group, host rule ---
resource "aws_acm_certificate" "web" {
  domain_name       = local.fqdn
  validation_method = "DNS"
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.web.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }
  zone_id         = data.aws_route53_zone.root.zone_id
  name            = each.value.name
  type            = each.value.type
  ttl             = 300
  records         = [each.value.record]
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "web" {
  certificate_arn         = aws_acm_certificate.web.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}

resource "aws_lb_listener_certificate" "web" {
  listener_arn    = data.aws_lb_listener.https.arn
  certificate_arn = aws_acm_certificate_validation.web.certificate_arn
}

resource "aws_lb_target_group" "web" {
  name        = local.name
  port        = 3000
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = data.aws_lb.gatekeeper.vpc_id

  health_check {
    path                = "/"
    matcher             = "200"
    interval            = 30
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
  deregistration_delay = 30
}

resource "aws_lb_listener_rule" "web" {
  listener_arn = data.aws_lb_listener.https.arn
  priority     = var.listener_rule_priority

  condition {
    host_header { values = local.serve_hosts }
  }
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }

  depends_on = [aws_lb_listener_certificate.web, aws_lb_listener_certificate.custom]
}

resource "aws_route53_record" "web" {
  zone_id = data.aws_route53_zone.root.zone_id
  name    = local.fqdn
  type    = "A"
  alias {
    name                   = data.aws_lb.gatekeeper.dns_name
    zone_id                = data.aws_lb.gatekeeper.zone_id
    evaluate_target_health = false
  }

  # Switch DNS only once the task is serving
  depends_on = [aws_ecs_service.app]
}

output "url" { value = "https://${local.fqdn}" }
output "hosts" { value = local.serve_hosts }
output "ecr_url" { value = aws_ecr_repository.app.repository_url }
output "ecs_cluster" { value = aws_ecs_cluster.this.name }
output "ecs_service" { value = aws_ecs_service.app.name }
