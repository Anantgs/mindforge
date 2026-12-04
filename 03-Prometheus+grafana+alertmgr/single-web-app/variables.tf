variable "region" { default = "us-east-1" }
variable "hosted_zone" { default = "devoops.biz" }
variable "hostname" { default = "web.devoops.biz" }
variable "vpc_cidr" { default = "10.30.0.0/16" }
variable "instance_type" { default = "t3.small" }
variable "repository" { default = "https://github.com/Anantgs/python-api-logging-web-project.git" }
variable "repository_ref" { default = "master" }
