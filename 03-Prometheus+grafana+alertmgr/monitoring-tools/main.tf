data "aws_availability_zones" "available" { state = "available" }
data "aws_route53_zone" "zone" {
  name         = var.zone_name
  private_zone = false
}
data "aws_ssm_parameter" "ami" { name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64" }
resource "aws_vpc" "monitoring" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "monitoring-vpc" }
}
resource "aws_internet_gateway" "main" { vpc_id = aws_vpc.monitoring.id }
resource "aws_subnet" "public" {
  count             = 2
  vpc_id            = aws_vpc.monitoring.id
  cidr_block        = cidrsubnet(aws_vpc.monitoring.cidr_block, 8, count.index)
  availability_zone = data.aws_availability_zones.available.names[count.index]
  tags              = { Name = "monitoring-public-${count.index + 1}" }
}
resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.monitoring.id
  cidr_block        = cidrsubnet(aws_vpc.monitoring.cidr_block, 8, count.index + 10)
  availability_zone = data.aws_availability_zones.available.names[count.index]
  tags              = { Name = "monitoring-private-${count.index + 1}" }
}
resource "aws_route_table" "public" { vpc_id = aws_vpc.monitoring.id }
resource "aws_route" "internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
resource "aws_eip" "nat" { domain = "vpc" }
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id
  depends_on    = [aws_route.internet, aws_route_table_association.public]
}
resource "aws_route_table" "private" { vpc_id = aws_vpc.monitoring.id }
resource "aws_route" "nat" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.main.id
}
resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

resource "aws_security_group" "alb" {
  name_prefix = "monitoring-alb-"
  vpc_id      = aws_vpc.monitoring.id
}
resource "aws_security_group" "nodes" {
  name_prefix = "monitoring-nodes-"
  vpc_id      = aws_vpc.monitoring.id
}
resource "aws_vpc_security_group_ingress_rule" "web" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
  ip_protocol       = "tcp"
}
resource "aws_vpc_security_group_ingress_rule" "grafana" {
  security_group_id            = aws_security_group.nodes.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 3000
  to_port                      = 3000
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_ingress_rule" "prometheus_alb" {
  security_group_id            = aws_security_group.nodes.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 9090
  to_port                      = 9090
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_ingress_rule" "alertmanager_alb" {
  security_group_id            = aws_security_group.nodes.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 9093
  to_port                      = 9093
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_ingress_rule" "internal" {
  for_each                     = toset(["9090", "9093", "9100"])
  security_group_id            = aws_security_group.nodes.id
  referenced_security_group_id = aws_security_group.nodes.id
  from_port                    = tonumber(each.key)
  to_port                      = tonumber(each.key)
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "alb" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
resource "aws_vpc_security_group_egress_rule" "nodes" {
  security_group_id = aws_security_group.nodes.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_secretsmanager_secret" "grafana" { name_prefix = "monitoring-grafana-" }
resource "aws_secretsmanager_secret_version" "grafana" {
  secret_id     = aws_secretsmanager_secret.grafana.id
  secret_string = var.grafana_admin_password
}
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "nodes" {
  name_prefix        = "monitoring-nodes-"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}
resource "aws_iam_role_policy" "secret" {
  role   = aws_iam_role.nodes.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.grafana.arn }] })
}
resource "aws_iam_instance_profile" "nodes" {
  name_prefix = "monitoring-nodes-"
  role        = aws_iam_role.nodes.name
}
locals {
  nodes = {
    prometheus1 = { subnet = 0, ip = "10.0.10.10", role = "prometheus1" }
    prometheus2 = { subnet = 1, ip = "10.0.11.10", role = "prometheus2" }
    grafana     = { subnet = 1, ip = "10.0.11.20", role = "grafana" }
  }
}
resource "aws_instance" "nodes" {
  for_each                    = local.nodes
  ami                         = data.aws_ssm_parameter.ami.value
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.private[each.value.subnet].id
  private_ip                  = each.value.ip
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.nodes.id]
  iam_instance_profile        = aws_iam_instance_profile.nodes.name
  root_block_device {
    volume_size = 30
    volume_type = "gp3"
    encrypted   = true
  }
  user_data  = templatefile("${path.module}/bootstrap.sh.tftpl", { role = each.value.role, region = var.region, secret_arn = aws_secretsmanager_secret.grafana.arn, grafana_hostname = var.grafana_hostname })
  tags       = { Name = "monitoring-${each.key}" }
  depends_on = [aws_route.nat, aws_route_table_association.private, aws_vpc_security_group_egress_rule.nodes, aws_iam_role_policy.secret, aws_iam_role_policy_attachment.ssm, aws_secretsmanager_secret_version.grafana]
}

resource "aws_lb" "grafana" {
  name               = "monitoring-grafana"
  load_balancer_type = "application"
  subnets            = aws_subnet.public[*].id
  security_groups    = [aws_security_group.alb.id]
}
resource "aws_lb_target_group" "grafana" {
  name     = "monitoring-grafana"
  port     = 3000
  protocol = "HTTP"
  vpc_id   = aws_vpc.monitoring.id
  health_check { path = "/api/health" }
}
resource "aws_lb_target_group_attachment" "grafana" {
  target_group_arn = aws_lb_target_group.grafana.arn
  target_id        = aws_instance.nodes["grafana"].id
  port             = 3000
}
resource "aws_lb_target_group" "prometheus" {
  name     = "monitoring-prometheus"
  port     = 9090
  protocol = "HTTP"
  vpc_id   = aws_vpc.monitoring.id
  health_check {
    path = "/-/ready"
  }
}
resource "aws_lb_target_group_attachment" "prometheus" {
  for_each         = toset(["prometheus1", "prometheus2"])
  target_group_arn = aws_lb_target_group.prometheus.arn
  target_id        = aws_instance.nodes[each.key].id
  port             = 9090
}
resource "aws_lb_target_group" "alertmanager" {
  name     = "monitoring-alertmanager"
  port     = 9093
  protocol = "HTTP"
  vpc_id   = aws_vpc.monitoring.id
  health_check { path = "/-/ready" }
}
resource "aws_lb_target_group_attachment" "alertmanager" {
  target_group_arn = aws_lb_target_group.alertmanager.arn
  target_id        = aws_instance.nodes["prometheus1"].id
  port             = 9093
}
resource "aws_acm_certificate" "alertmanager" {
  domain_name       = var.alertmanager_hostname
  validation_method = "DNS"
  lifecycle { create_before_destroy = true }
}
resource "aws_route53_record" "alertmanager_validation" {
  for_each        = { for d in aws_acm_certificate.alertmanager.domain_validation_options : d.domain_name => d }
  zone_id         = data.aws_route53_zone.zone.zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 60
  allow_overwrite = true
}
resource "aws_acm_certificate_validation" "alertmanager" {
  certificate_arn         = aws_acm_certificate.alertmanager.arn
  validation_record_fqdns = [for r in aws_route53_record.alertmanager_validation : r.fqdn]
}
resource "aws_lb_listener_certificate" "alertmanager" {
  listener_arn    = aws_lb_listener.https.arn
  certificate_arn = aws_acm_certificate_validation.alertmanager.certificate_arn
}
resource "aws_acm_certificate" "site" {
  domain_name               = var.grafana_hostname
  subject_alternative_names = [var.prometheus_hostname]
  validation_method         = "DNS"
  lifecycle { create_before_destroy = true }
}
resource "aws_route53_record" "validation" {
  for_each        = { for d in aws_acm_certificate.site.domain_validation_options : d.domain_name => d }
  zone_id         = data.aws_route53_zone.zone.zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 60
  allow_overwrite = true
}
resource "aws_acm_certificate_validation" "site" {
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]
}
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.grafana.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.grafana.arn
  port              = 443
  protocol          = "HTTPS"
  certificate_arn   = aws_acm_certificate_validation.site.certificate_arn
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not available"
      status_code  = "403"
    }
  }
}
resource "aws_lb_listener_rule" "grafana" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.grafana.arn
  }
  condition {
    host_header {
      values = [var.grafana_hostname]
    }
  }
}
resource "aws_lb_listener_rule" "prometheus" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 20
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.prometheus.arn
  }
  condition {
    host_header {
      values = [var.prometheus_hostname]
    }
  }
}
resource "aws_lb_listener_rule" "alertmanager" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 30
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.alertmanager.arn
  }
  condition {
    host_header { values = [var.alertmanager_hostname] }
  }
}
resource "aws_route53_record" "names" {
  for_each = toset([var.grafana_hostname, var.prometheus_hostname, var.alertmanager_hostname])
  zone_id  = data.aws_route53_zone.zone.zone_id
  name     = each.value
  type     = "A"
  alias {
    name                   = aws_lb.grafana.dns_name
    zone_id                = aws_lb.grafana.zone_id
    evaluate_target_health = true
  }
}
output "grafana_url" { value = "https://${var.grafana_hostname}" }
output "prometheus_url" { value = "https://${var.prometheus_hostname}" }
output "alertmanager_url" { value = "https://${var.alertmanager_hostname}" }
output "instance_ids" { value = { for name, instance in aws_instance.nodes : name => instance.id } }
