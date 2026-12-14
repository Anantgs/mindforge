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
  region  = var.aws_region
}

# Resource Block
resource "aws_instance" "ec2demo" {
  ami           = data.aws_ami.latest_amazon_linux.id
  instance_type = var.instance_type
  vpc_security_group_ids = [ aws_security_group.vpc-ssh.id , aws_security_group.vpc-web.id ] 
  key_name = var.instance_keypair
  user_data = file("app-install.sh")
  tags = {
    Name = var.instance_name
  }
}


## ec2_bastion_public_instance_ids
output "ec2_bastion_public_instance_ids" {
  description = "List of IDs of instances"
  value       = aws_instance.ec2demo.id
}

## ec2_bastion_public_ip
output "ec2_bastion_eip" {
  description = "Elastic IP associated to the Bastion Host"
  value       = aws_instance.ec2demo.public_ip
}

## ec2_instance_public_dns
output "ec2_instance_public_dns" {
  description = "Public DNS of the EC2 instance"
  value       = aws_instance.ec2demo.public_dns
}

## ec2 instance arn
output "ec2_instance_arn" {
  description = "ARN of the EC2 instance"
  value       = aws_instance.ec2demo.arn
}

## Get volume ids attached to the instance
output "ec2_instance_instance_state" {
  description = "List of volume IDs attached to the instance"
  value       = aws_instance.ec2demo.instance_state
}