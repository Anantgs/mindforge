variable "region" { default = "us-east-1" }
variable "zone_name" { default = "devoops.biz" }
variable "hostname" { default = "commerce.devoops.biz" }
variable "instance_type" { default = "t3.small" }
variable "db_instance_class" { default = "db.t4g.micro" }
variable "db_password" {
  type        = string
  sensitive   = true
  description = "Alphanumeric lab DB password (16-64 characters); stored in Terraform state."
  validation {
    condition     = can(regex("^[A-Za-z0-9]{16,64}$", var.db_password))
    error_message = "Use a 16-64 character alphanumeric password."
  }
}
variable "flask_secret_key" {
  type        = string
  sensitive   = true
  description = "Shared alphanumeric Flask session key (32-128 characters); stored in Terraform state."
  validation {
    condition     = can(regex("^[A-Za-z0-9]{32,128}$", var.flask_secret_key))
    error_message = "Use a 32-128 character alphanumeric session key."
  }
}
