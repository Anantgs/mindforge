variable "environment" {
  type    = string
  default = "dev"
}


resource "aws_instance" "myec2vm" {
  count         = var.environment == "prod" ? 3 : 2 
  instance_type = var.environment == "prod" ? "t2.large" : "t3.micro"
  ami           = data.aws_ami.amzlinux2.id

  tags = {
    Name        = "production-server"
    Environment = var.environment
  }
}