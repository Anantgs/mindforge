variable "server_names" {
  default = ["api", "worker", "cron"]  
  # default = ["api", "cron"]
}

resource "aws_instance" "servers" {
  count           = length(var.server_names)
  #for_each        =  toset(var.server_names)
  ami             = data.aws_ami.amzlinux2.id
  instance_type   = "t2.micro"

  tags = {
    Name  = var.server_names[count.index]
    #Name = each.key
  }
}

output "instance_id"{
    description = "This is output variable for instance id"
    value = aws_instance.servers[*].id
    #value = aws_instance.servers[1].id
    #value = aws_instance.servers["api"].id
    #value = values(aws_instance.servers)[*].id
}

output "for_each_id"{
    description = "This is for_each instance id"
    value       = [for instance in aws_instance.servers : instance.id]
}

output "map_id"{
    description = "This is for_each instance id"
    value       = {for instance in aws_instance.servers : instance.public_dns => instance.id}
}