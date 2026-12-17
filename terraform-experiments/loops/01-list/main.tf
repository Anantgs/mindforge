# Terraform Block
terraform {
  required_version = ">= 1.6" # which means any version equal & above 0.14 like 0.15, 0.16 etc and < 1.xx
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# Provider Block
provider "aws" {
  region  = "us-east-1"
}


variable "instance_set" {
  type = list(string)
  default = ["t2.micro", "t3.micro"]
}

resource "aws_instance" "myec2vm" {
  for_each = toset(var.instance_set)
  # for_each = var.instance_set  # [Try this for better understanding] This would not work as `for_each` requires a map or set, not a list.
  ami      = data.aws_ami.amzlinux2.id
  instance_type = each.value
  tags = {
    "Name" = "ec2-instance-${each.value}"
  }
}

# Output - For Loop with Set
output "instance_ids" {
  description = "The IDs of EC2 instances"
  value       = [for instance in aws_instance.myec2vm : instance.id]
}

# Output - For Loop with Set
output "instance_private_ips" {
  description = "Private ip of an instance"
  value       = [for private_ip in aws_instance.myec2vm : private_ip.private_ip]
}

# Output DNS
output "dns_of_ec2"{
    description = "This give dns of ec2 instance"
    value = [ for dns in aws_instance.myec2vm : dns.public_dns]
}