# Commerce application on AWS

Terraform deploys the [commerce application](https://github.com/Anantgs/commerse-rds-project) in `us-east-1`. An existing public Route 53 hosted zone must be delegated from your domain registrar. The default address is `https://commerce.devoops.biz`.

```mermaid
flowchart TB
  Internet --> DNS[Route 53: commerce.devoops.biz]
  DNS --> ALB[Public ALB in two public subnets; ACM HTTPS]
  subgraph VPC["VPC 172.16.0.0/16 in us-east-1"]
    ALB --> App1[Private EC2 application: AZ 1]
    ALB --> App2[Private EC2 application: AZ 2]
    NAT[One public NAT gateway] --> Internet
    App1 --> NAT
    App2 --> NAT
    App1 --> DB[(Private RDS PostgreSQL primary)]
    App2 --> DB
    DB -. synchronous standby .-> Standby[(RDS standby: another AZ)]
  end
```

The two RDS nodes are one Multi-AZ DB instance with an automatically managed standby, not two independently writable databases. There are no public IP addresses on EC2 or RDS. The single NAT gateway is an AZ-level dependency. EC2 instances are fixed, without Auto Scaling or automatic replacement. The database is encrypted and retains automated backups for seven days. This is a lab design, not a production security review.

## Prerequisites

- Terraform 1.6+, AWS CLI credentials with permissions for VPC, EC2, RDS, IAM, Secrets Manager, ACM, ELB and Route 53, and the Session Manager plugin for shell access.
- Public Route 53 hosted zone `devoops.biz` in the selected account, with its name servers delegated at the registrar; the requested hostname must not already belong to another service.
- Regional service quotas and capacity for two EC2 instances, a public ALB, a NAT gateway and a Multi-AZ PostgreSQL DB. These resources incur charges while running, including NAT and RDS standby charges.
- Keep Terraform state private: it contains database and application secrets in plaintext even though Terraform marks inputs sensitive. Do not commit state, `.tfvars`, or credentials. A protected encrypted remote backend with locking is recommended for shared use.

## Deploy

From WSL/Linux:

```bash
cd '/mnt/d/devops-notes/03-Prometheus+grafana+alertmgr/commerce-application'
aws sts get-caller-identity
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars if your hosted zone, hostname or instance sizes differ.
# Generate secrets locally once; never paste them into chat or commit them.
bash prepare-secrets.sh
terraform init
terraform fmt -check
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

Keep `secrets.auto.tfvars.json` secure and backed up for subsequent plans: changing `db_password` changes the database credential; changing the Flask key invalidates existing sessions. The values are also stored in Terraform state and the project Secrets Manager secret. Protect all copies. `tfplan` contains secrets and is ignored by Git.

The first EC2 instance creates the schema and sample catalog; both run the same application and use the same RDS endpoint and Flask key. Bootstrapping clones the repository, installs its dependencies and starts Gunicorn with systemd. AWS resource creation and instance bootstrap are separate: `terraform apply` completing does not guarantee that the website is ready. Certificate validation can wait until DNS delegation is correct.

## Verify the deployment

Run the following checks from WSL/Linux after `terraform apply` completes. Bootstrap can take several minutes after Terraform finishes.

```bash
cd '/mnt/d/devops-notes/03-Prometheus+grafana+alertmgr/commerce-application'
terraform output
curl -I https://commerce.devoops.biz/
```

Expect HTTP `200`. Open the URL in a browser and confirm that the catalog shows products. The catalog reads from the database, but this alone does not verify that checkout writes orders. If you changed the hostname, use the `website_url` shown in `terraform output`.

### Check both application servers

```bash
aws elbv2 describe-target-health --region us-east-1 \
  --target-group-arn "$(terraform output -raw target_group_arn)" \
  --output table
```

Both registered targets should report `healthy`. An `initial` state means registration or health checks are still in progress.

### Install the Session Manager plugin

The private instances are accessed through AWS Systems Manager. If `aws ssm start-session` reports `SessionManagerPlugin is not found`, install the plugin on your **WSL machine**, not on EC2. For 64-bit x86 Ubuntu/Debian, as root:

```bash
cd /tmp
curl -fsSL \
  'https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb' \
  -o session-manager-plugin.deb
dpkg -i session-manager-plugin.deb
session-manager-plugin
```

For ARM64 or other operating systems, use the appropriate package in the [AWS installation instructions](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html). Installation requires administrator privileges; non-root users can use `sudo dpkg -i session-manager-plugin.deb`.

### Connect to an application server

From the project directory in WSL, choose the first current instance from Terraform output:

```bash
cd '/mnt/d/devops-notes/03-Prometheus+grafana+alertmgr/commerce-application'
aws ssm start-session --region us-east-1 \
  --target "$(terraform output -json instance_ids | python3 -c 'import json,sys; print(json.load(sys.stdin)[0])')"
```

The instance IDs can change after redeployment. To select the second server, replace `[0]` with `[1]`. Inside the instance, check the service:

```bash
sudo systemctl status commerce --no-pager
sudo journalctl -u commerce -n 100 --no-pager
sudo tail -n 100 /var/log/commerce-bootstrap.log
curl -I http://127.0.0.1:8000/
```

### Verify an order in PostgreSQL

1. Add an item to the cart and complete checkout on the website. Note the order details.
2. Connect to an application instance as described above. Run the following command **inside the instance**. It uses the application's configured database connection and does not print credentials:

```bash
cd /opt/commerce
sudo bash -c 'set -a; source /etc/commerce/commerce.env; set +a; .venv/bin/python -c "
from app import app, db
from sqlalchemy import text

with app.app_context():
    print(\"Database:\", db.session.execute(text(\"SELECT current_database()\")).scalar())
    for row in db.session.execute(text(\"SELECT id, customer_email, status, total FROM orders ORDER BY id DESC LIMIT 10\")):
        print(row)
"'
```

The database should be `commerce`, and the new order should appear in the results. This output includes customer email addresses; handle it accordingly. To inspect order items when connected with a PostgreSQL client to the `commerce` database, run:

```sql
SELECT * FROM order_items ORDER BY id DESC LIMIT 20;
```

The Multi-AZ standby is not directly readable; it provides failover rather than a read endpoint. To leave the instance, type `exit`.

### Troubleshooting

A 502 or 503 can occur while installation starts or when the application fails; check the bootstrap and service logs, target health, outbound NAT access and DNS. A 500 may mean the database connection or initialization failed. The ALB health check uses `/`, which requires a working database. If Session Manager cannot connect after its plugin is installed, check that the instance is running and appears online in Systems Manager, and that your AWS identity has session permissions.

## Teardown

Destroying removes the application and its live database. Preserve any data you need first. RDS deletion protection is enabled, so disable it before destroying:

```bash
aws rds modify-db-instance \
  --region us-east-1 \
  --db-instance-identifier commerce-application-db \
  --no-deletion-protection \
  --apply-immediately

aws rds wait db-instance-available \
  --region us-east-1 \
  --db-instance-identifier commerce-application-db

cd '/mnt/d/devops-notes/03-Prometheus+grafana+alertmgr/commerce-application'
terraform destroy
```

Review the plan and confirm when prompted. Keep the original secrets file available. If a previous `terraform destroy` failed with `Cannot delete protected DB Instance`, some resources may already be gone; run the same commands to disable protection and retry. Do not run a normal `terraform apply` between disabling protection and destroying: the configuration still enables it.

RDS creates a final snapshot named `commerce-application-final`. If that snapshot already exists, choose a different `final_snapshot_identifier` in `main.tf` before retrying. Retained snapshots and other retained resources can continue to incur charges.
