data "aws_availability_zones" "available" { state = "available" }
data "aws_route53_zone" "zone" {
  name = var.hosted_zone
  private_zone = false
}
data "aws_ssm_parameter" "ami" { name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64" }

resource "aws_vpc" "web" {
  cidr_block = var.vpc_cidr
  enable_dns_support = true
  enable_dns_hostnames = true
  tags = { Name = "single-web-app-vpc" }
}
resource "aws_internet_gateway" "web" { vpc_id = aws_vpc.web.id }
resource "aws_subnet" "public" {
  count = 2
  vpc_id = aws_vpc.web.id
  cidr_block = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone = data.aws_availability_zones.available.names[count.index]
  tags = { Name = "single-web-app-public-${count.index + 1}" }
}
resource "aws_subnet" "private" {
  vpc_id = aws_vpc.web.id
  cidr_block = cidrsubnet(var.vpc_cidr, 8, 10)
  availability_zone = data.aws_availability_zones.available.names[0]
  tags = { Name = "single-web-app-private" }
}
resource "aws_route_table" "public" { vpc_id = aws_vpc.web.id }
resource "aws_route" "public" {
  route_table_id = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id = aws_internet_gateway.web.id
}
resource "aws_route_table_association" "public" {
  count = 2
  subnet_id = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
resource "aws_eip" "nat" { domain = "vpc" }
resource "aws_nat_gateway" "web" {
  allocation_id = aws_eip.nat.id
  subnet_id = aws_subnet.public[0].id
  depends_on = [aws_route.public, aws_route_table_association.public]
}
resource "aws_route_table" "private" { vpc_id = aws_vpc.web.id }
resource "aws_route" "private" {
  route_table_id = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id = aws_nat_gateway.web.id
}
resource "aws_route_table_association" "private" {
  subnet_id = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

resource "aws_security_group" "alb" {
  name_prefix = "single-web-alb-"
  vpc_id = aws_vpc.web.id
}
resource "aws_security_group" "app" {
  name_prefix = "single-web-app-"
  vpc_id = aws_vpc.web.id
}
resource "aws_vpc_security_group_ingress_rule" "alb" {
  for_each = toset(["80", "443"])
  security_group_id = aws_security_group.alb.id
  cidr_ipv4 = "0.0.0.0/0"
  from_port = tonumber(each.key)
  to_port = tonumber(each.key)
  ip_protocol = "tcp"
}
resource "aws_vpc_security_group_ingress_rule" "app" {
  security_group_id = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port = 8080
  to_port = 8080
  ip_protocol = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "alb" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4 = "0.0.0.0/0"
  ip_protocol = "-1"
}
resource "aws_vpc_security_group_egress_rule" "app" {
  security_group_id = aws_security_group.app.id
  cidr_ipv4 = "0.0.0.0/0"
  ip_protocol = "-1"
}

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "app" {
  name_prefix = "single-web-app-"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}
resource "aws_iam_role_policy_attachment" "ssm" {
  role = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}
resource "aws_iam_instance_profile" "app" {
  name_prefix = "single-web-app-"
  role = aws_iam_role.app.name
}
resource "aws_instance" "app" {
  ami = data.aws_ssm_parameter.ami.value
  instance_type = var.instance_type
  subnet_id = aws_subnet.private.id
  associate_public_ip_address = false
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile = aws_iam_instance_profile.app.name
  user_data = templatefile("${path.module}/bootstrap.sh.tftpl", { repository = var.repository, repository_ref = var.repository_ref })
  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted = true
  }
  tags = { Name = "single-web-app" }
  depends_on = [aws_route.private, aws_route_table_association.private, aws_vpc_security_group_egress_rule.app, aws_iam_role_policy_attachment.ssm]
}

resource "aws_lb" "web" {
  name = "single-web-app"
  load_balancer_type = "application"
  security_groups = [aws_security_group.alb.id]
  subnets = aws_subnet.public[*].id
}
resource "aws_lb_target_group" "app" {
  name = "single-web-app"
  port = 8080
  protocol = "HTTP"
  vpc_id = aws_vpc.web.id
  health_check { path = "/api/health" }
}
resource "aws_lb_target_group_attachment" "app" {
  target_group_arn = aws_lb_target_group.app.arn
  target_id = aws_instance.app.id
  port = 8080
}
resource "aws_acm_certificate" "app" {
  domain_name = var.hostname
  validation_method = "DNS"
  lifecycle { create_before_destroy = true }
}
resource "aws_route53_record" "validation" {
  for_each = { for d in aws_acm_certificate.app.domain_validation_options : d.domain_name => d }
  zone_id = data.aws_route53_zone.zone.zone_id
  name = each.value.resource_record_name
  type = each.value.resource_record_type
  records = [each.value.resource_record_value]
  ttl = 60
  allow_overwrite = true
}
resource "aws_acm_certificate_validation" "app" {
  certificate_arn = aws_acm_certificate.app.arn
  validation_record_fqdns = [for record in aws_route53_record.validation : record.fqdn]
}
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port = 80
  protocol = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port = "443"
      protocol = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.web.arn
  port = 443
  protocol = "HTTPS"
  certificate_arn = aws_acm_certificate_validation.app.certificate_arn
  default_action {
    type = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
resource "aws_lb_listener_rule" "block_controls" {
  listener_arn = aws_lb_listener.https.arn
  priority = 10
  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Use Session Manager to control the log generator."
      status_code = "403"
    }
  }
  condition {
    path_pattern { values = ["/api/start", "/api/stop"] }
  }
}
resource "aws_route53_record" "app" {
  zone_id = data.aws_route53_zone.zone.zone_id
  name = var.hostname
  type = "A"
  alias {
    name = aws_lb.web.dns_name
    zone_id = aws_lb.web.zone_id
    evaluate_target_health = true
  }
}
output "website_url" { value = "https://${var.hostname}" }
output "instance_id" { value = aws_instance.app.id }
output "private_ip" { value = aws_instance.app.private_ip }
output "vpc_id" { value = aws_vpc.web.id }
