variable "region" { default = "us-east-1" }
variable "zone_name" { default = "devoops.biz" }
variable "grafana_hostname" { default = "grafana.devoops.biz" }
variable "prometheus_hostname" { default = "prometheus.devoops.biz" }
variable "alertmanager_hostname" { default = "alertmanager.devoops.biz" }
variable "instance_type" { default = "t3.small" }
variable "grafana_admin_password" {
  type        = string
  sensitive   = true
  description = "Grafana initial admin password; stored in Terraform state and Secrets Manager."
}
