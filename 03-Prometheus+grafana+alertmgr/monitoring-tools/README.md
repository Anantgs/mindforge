# Prometheus HA monitoring lab

Two independent Prometheus instances run in separate AZs, with one Alertmanager on Prometheus 1 and one Grafana on its own EC2 instance. A public ALB terminates HTTPS for Grafana. This is a lab: Grafana, Alertmanager and the single NAT gateway are single points of failure, and local root EBS data is lost if an instance is terminated. No Auto Scaling Group is used.

```text
Internet -> Route 53 -> HTTPS ALB / ACM -> private Grafana EC2
                                               |        |
                                    Prometheus 1      Prometheus 2
                                    + Alertmanager    (separate TSDB)
                                               \        /
                                             node exporters
```

## Deploy

Requires an AWS account, a publicly delegated Route 53 hosted zone for `devoops.biz`, Terraform and AWS CLI. Run only after inspecting the plan and expected charges (three EC2 instances, EBS, ALB, NAT Gateway, public IPv4, Secrets Manager and traffic). Never commit state: Grafana's password is stored in Terraform state and Secrets Manager. The lab instances share one IAM role which can read that secret; use separate roles and a proper secrets lifecycle for production.

```bash
cd 03-Prometheus+grafana+alertmgr/monitoring-tools
cp terraform.tfvars.example terraform.tfvars
read -rsp 'Grafana admin password: ' TF_VAR_grafana_admin_password; export TF_VAR_grafana_admin_password; echo
terraform init
terraform validate
terraform plan
terraform apply
```

Use a strong single-line password, without carriage returns or newlines. Wait for EC2 boot and ALB target health; apply completion does not guarantee service readiness. Open `https://grafana.devoops.biz`, log in as `admin`, and change the initial password. Two provisioned data sources, `Prometheus-1` and `Prometheus-2`, are available; switch manually when one is unavailable.

`https://prometheus.devoops.biz` routes publicly through the ALB to both Prometheus instances. This endpoint is **unauthenticated and accessible to everyone**: it exposes metrics and operational information. Restrict it and add authentication when possible. The two servers have independent histories, so successive requests may reach different replicas; this is not a merged or deduplicated query view. You can also use Session Manager port forwarding to inspect a specific Prometheus privately:

The Terraform configuration also exposes `https://alertmanager.devoops.biz` without authentication. Anyone able to reach it can inspect alerts and create or modify silences; restrict access and add authentication before using it for real alerts. This address is only created after the updated Terraform is applied.

The EC2 bootstrap waits for the public and private route associations, retries package and binary downloads, and retrieves the Grafana secret with retries. It installs pinned Prometheus 2.55.1, Alertmanager 0.27.0, node exporter 1.8.2, and Grafana OSS 11.3.0 directly on Amazon Linux 2023 x86_64. Downloaded artifacts are checked against pinned SHA-256 checksums. Review and upgrade these older pinned versions for security before using this lab outside an isolated environment. Terraform apply completion alone does not prove cloud-init or service startup succeeded: use the checks below and check the ALB target groups before testing the URLs.

### Existing Docker deployment

This bootstrap is for **fresh instances**, not an in-place migration. Changing EC2 user data in Terraform does not automatically run cloud-init again on existing instances; applying may stop/start them, and replacement or destruction can delete their root EBS volumes. Do not run the fresh bootstrap over running containers: services use the same ports and the new installation uses different data paths.

Before migrating, back up each Prometheus TSDB under `/opt/monitoring/prometheus/data`, Alertmanager state and configuration under `/opt/monitoring/alertmanager`, and Grafana's SQLite data, dashboards, provisioning and configuration under `/opt/monitoring/grafana`. Verify backups and schedule downtime. Migration needs a separately reviewed procedure to stop the container services, transfer ownership and data into the native paths, and validate each service before switching traffic. No migration or redeployment is performed by this documentation change.

```bash
terraform output instance_ids
aws ssm start-session --region us-east-1 --target <PROMETHEUS-INSTANCE-ID> \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["9090"],"localPortNumber":["9090"]}'
```

Open `http://localhost:9090`. The AWS CLI Session Manager plugin is required on the client. No inbound SSH is configured.

## Verify

From an instance via Session Manager: `sudo systemctl status node-exporter prometheus alertmanager` (only Prometheus 1 has Alertmanager), `curl http://127.0.0.1:9090/-/ready`, and `sudo journalctl -u prometheus -n 100 --no-pager`. On Grafana use `sudo systemctl status grafana-server` and `curl http://127.0.0.1:3000/api/health`. Bootstrap failures appear in `/var/log/cloud-init-output.log`.

Native configurations live in `/etc/prometheus/`, `/etc/alertmanager/`, and `/etc/grafana/`; their data directories are `/var/lib/prometheus`, `/var/lib/alertmanager`, and `/var/lib/grafana`. Grafana's initial password environment file is root-readable at `/etc/grafana/lab.env`; do not print or share it. Changing the Grafana password later changes its database, not the Terraform or Secrets Manager initial secret.

Each Prometheus scrapes both Prometheus endpoints and all three monitoring nodes. A `MonitoringTargetDown` rule is included and replica labels are removed from outgoing alerts to enable Alertmanager deduplication. **No email, Slack or other receiver is configured**: alerts are evaluated but notifications are not delivered until a receiver is added. Test by stopping a noncritical exporter, waiting over two minutes, checking Prometheus Alerts and Alertmanager, then restarting it.

## Existing workloads

This first deployment monitors the three monitoring instances only. It does not create VPC peering or install exporters in the commerce or RDS lab VPCs. To scrape private workload instances, separately configure routing and security groups and install exporters. RDS CloudWatch metrics need a CloudWatch exporter or Grafana CloudWatch data source with appropriate IAM; no database metrics are collected by default. Prometheus replicas have independent local data; there is no automatic query failover, long-term shared storage, or merged history.

## Recovery and cleanup

Both Prometheus nodes use their own encrypted root EBS volume. If one fails, the other keeps scraping; Alertmanager notifications stop if Prometheus 1 fails. Back up Grafana and TSDB data if needed; removing instances may delete their root volumes. `terraform destroy` removes this stack and can permanently delete its data; review the destroy plan and DNS impact first. Existing RDS labs are separate and are not included.
