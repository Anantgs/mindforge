variable "instance_map" {
  type = map(string)
  default = {
    "Instance-A" = "t2.micro"
    "Instance-B" = "t3.micro"
  }
}

resource "aws_instance" "myec2vm" {
  for_each = var.instance_map
  ami      = data.aws_ami.amzlinux2.id
  instance_type = each.value
  tags = {
    "Name" = "ec2-instance-${each.key}"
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