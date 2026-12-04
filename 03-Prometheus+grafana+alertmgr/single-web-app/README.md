# Single Python web app

Terraform deploys the [Python API logging project](https://github.com/Anantgs/python-api-logging-web-project) on one private EC2 instance, behind a public HTTPS Application Load Balancer in `us-east-1`.

```text
Browser -> Route 53 web.devoops.biz -> HTTPS ALB (2 public subnets / 2 AZs)
                                      -> EC2 app :8080 (1 private subnet)
                                         -> NAT Gateway -> internet / GitHub
```

The ALB requires at least two AZs, so this uses two public subnets even though the sketch shows one. It uses the private `10.30.0.0/16` CIDR instead of `12.0.0.0/16`, which is public address space. A single app instance and NAT Gateway make this a lab, not an HA deployment. VPC peering and Prometheus scraping are not configured; the existing monitoring VPC cannot reach this private instance until routes and security groups are added.

## Deploy

Prerequisites: AWS credentials, Terraform, and a publicly delegated Route 53 hosted zone for `devoops.biz`. Set a different `hostname` if `web.devoops.biz` is already used. Confirm the plan and expected charges: NAT Gateway, ALB, EC2, EBS and public IPv4 are billable even at low traffic.

```bash
cd /mnt/d/devops-notes/03-Prometheus+grafana+alertmgr/single-web-app
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform validate
terraform plan
terraform apply
terraform output
```

EC2 boot clones the requested GitHub repository's `master` branch and starts a single-worker Gunicorn service as a dedicated `webapp` user. Use `repository_ref` to choose a release branch or tag. Startup retries dependency downloads; Terraform apply completing does not guarantee cloud-init, DNS validation or ALB health checks have finished. Monitor the instance's boot log and target health before declaring success.

## Test and operate

```bash
curl -i https://web.devoops.biz/api/health
curl -i https://web.devoops.biz/api/status
aws ssm start-session --region us-east-1 --target "$(terraform output -raw instance_id)"
```

Inside the Session Manager session:

```bash
sudo systemctl status single-web-app --no-pager
sudo journalctl -u single-web-app -n 100 --no-pager
sudo tail -n 100 /var/log/cloud-init-output.log
curl -i http://127.0.0.1:8080/api/health
```

The public ALB blocks `/api/start` and `/api/stop` because the upstream controls have no authentication and can generate approximately 10 MB of logs per minute. Use the instance locally when deliberately testing:

```bash
curl -X POST http://127.0.0.1:8080/api/start
curl http://127.0.0.1:8080/api/stats
curl -X POST http://127.0.0.1:8080/api/stop
```

Other API endpoints are public and expose system information. Restrict access or add authentication before production use. The web UI's start/stop buttons will receive 403 through the public ALB; the local commands above remain available. Logs rotate under `/var/log/python-api-logging`, and the upstream application can retain approximately 2 GB; monitor free disk space.

## Cleanup

Review `terraform plan -destroy` before `terraform destroy`. Destroy removes the EC2 root volume and its local logs. Back up any data you need first. This project has independent Terraform state and does not manage the existing monitoring stack.
