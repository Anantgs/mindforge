#variable "ports" {
#  description = "TCP ports to allow"
#  type        = list(number)
#  default     = [80, 443, 8080, 8081, 8085]
#}


variable "ingress_rules" {
  type = list(object({
    name        = string
    from_port   = number
    to_port     = number
    protocol    = string
    cidr_blocks = list(string)
  }))
  default = [
    { 
      name        = "ssh"  
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = ["10.0.1.0/24"]
    },
    {
      name        = "https"   
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = ["10.0.0.0/8"]
    }
  ]
}

#resource "aws_security_group" "mysg" {
#    name        = "web-server-sg"
#    dynamic "ingress" {        
#        for_each    = var.ports
#        content {
#            from_port   = ingress.value
#            to_port     = ingress.value
#            protocol    = "tcp"
#            cidr_blocks = ["0.0.0.0/0"]
#        }
#    }
#}

resource "aws_security_group" "mysg" {
    name        = "web-server-sg"
    dynamic "ingress" {        
        for_each    = {for rule in var.ingress_rules : rule.name => rule }
        content {
            from_port   = ingress.value.from_port
            to_port     = ingress.value.to_port
            protocol    = "tcp"
            cidr_blocks = ingress.value.cidr_blocks
        }
    }
}