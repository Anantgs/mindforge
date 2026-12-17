variable "environment" {
  default = "prod"
}

variable "application" {
  default = "payment"
}

locals {
  name_prefix = "${var.application}-${var.environment}"

  instance_type = var.environment == "prod" ? "t3.micro" : "t2.micro"

  common_tags = {
    Environment = var.environment
    Application = var.application
    ManagedBy   = "Terraform"
  }
}

resource "aws_instance" "myec2vm" {
  ami           = "ami-xxxxxxxx"
  instance_type = local.instance_type

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-ec2"
  })
}

resource "aws_security_group" "mysg" {
  name = "${local.name_prefix}-sg"

  tags = local.common_tags
}