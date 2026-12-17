variable "instance_object" {
  type = list(object({
    name = string
    enabled = bool
    instance_type = string
    env = string
  }))
  default = [
  {
    name = "instance A"
    enabled = true
    instance_type = "t2.micro"
    env = "dev"
  },
  {
    name = "instance B"
    enabled = false
    instance_type = "t2.micro"
    env = "prod"
  },
  ]
}

resource "aws_instance" "list_of_objects" {
    for_each      = { for inst in var.instance_object : inst.name => inst }
    ami           = data.aws_ami.amzlinux2.id
    instance_type = each.value.instance_type
    tags = {
      Name = each.value.name
      Env = each.value.env
    }
}

# Output - For Loop with Map
output "for_output_map1" {
  description = "For Loop with Map"
  value = {for instance in aws_instance.list_of_objects: instance.id => instance.public_dns}
}

# Output - For Loop with list
output "for_output_list" {
  description = "For Loop with List"
  value = [for instance in aws_instance.list_of_objects: instance.public_dns]
}