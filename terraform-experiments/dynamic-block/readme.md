# Terraform Dynamic Blocks — Security Group Lab

## Objective
Create one AWS security group with multiple ingress rules using a dynamic block. Understand the difference between resource-level `for_each` and nested-block `for_each`.

## Prerequisites
- Terraform installed and AWS credentials configured.
- An AWS default VPC in `us-east-1` (or specify your existing VPC ID in the security group).

## 1. Understand the problem
Without dynamic blocks, each ingress rule must be written separately:

```hcl
resource "aws_security_group" "mysg" {
  name = "web-server-sg"

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8"]
  }
}
```

If you need 20 rules, this approach becomes repetitive. Replace the above resource with the dynamic version below; do not keep both.

## 2. Project structure

```text
terraform-dynamic-blocks/
├── main.tf
├── variables.tf
├── terraform.tfvars
└── outputs.tf
```

### main.tf

```hcl
terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

resource "aws_security_group" "mysg" {
  name        = "web-server-sg"
  description = "Dynamic ingress rules lab"

  dynamic "ingress" {
    for_each = var.ports

    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }
  
}
```

### variables.tf

```hcl
variable "ports" {
  description = "TCP ports to allow"
  type        = list(number)
  default     = [80, 443, 8080]
}
```

### terraform.tfvars

```hcl
ports = [80, 443, 8080]
```

### outputs.tf

```hcl
output "security_group_id" {
  value = aws_security_group.mysg.id
}

output "allowed_ports" {
  value = var.ports
}
```

## 3. How the dynamic block works

```text
var.ports = [80, 443, 8080]
             |    |    |
             v    v    v
          dynamic ingress
                  |
                  v
          One security group
          +-- TCP 80
          +-- TCP 443
          +-- TCP 8080
```

- `dynamic "ingress"` generates nested blocks named `ingress`.
- `for_each = var.ports` iterates over the list. Unlike resource-level `for_each`, dynamic blocks can iterate directly over lists.
- `ingress.value` is the current port. `ingress.key` is its list index.
- `content` defines the nested block generated for each element.

## 4. Run the lab

```bash
terraform init
terraform fmt
terraform validate
terraform plan
terraform apply
```

Review the plan before approving. In the AWS console, navigate to EC2 > Security Groups > web-server-sg > Inbound rules. Verify three TCP rules. This lab intentionally does not create EC2 instances or configure outbound access.

## 5. Modify the rules
Change `terraform.tfvars`:

```hcl
ports = [80, 443, 8443]
```

Run `terraform plan` and inspect the changes. Terraform should remove the 8080 rule and add 8443 without replacing the security group. Apply if the plan matches your expectations.

## 6. Advanced example: different CIDRs and protocols
Replace the previous variable and dynamic block with the following definitions (and update tfvars and the allowed_ports output accordingly).

```hcl
variable "ingress_rules" {
  type = list(object({
    from_port   = number
    to_port     = number
    protocol    = string
    cidr_blocks = list(string)
  }))
  default = [
    {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = ["10.0.1.0/24"]
    },
    {
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = ["10.0.0.0/8"]
    }
  ]
}
```

Inside the security group:

```hcl
dynamic "ingress" {
  for_each = var.ingress_rules
  iterator = rule

  content {
    from_port   = rule.value.from_port
    to_port     = rule.value.to_port
    protocol    = rule.value.protocol
    cidr_blocks = rule.value.cidr_blocks
  }
}
```

Remove the old `ports` assignment from tfvars and replace the old `allowed_ports` output with `value = var.ingress_rules` (or remove that output).

## 7. Resource for_each vs dynamic blocks

| Feature | Resource for_each | Dynamic block |
|---|---|---|
| Purpose | Multiple resource instances | Multiple nested blocks |
| Input | Map or set of strings | Collection or structural value |
| Default iterator | each.value | Block name, e.g. ingress.value |
| Example | Three security groups | Three rules in one security group |

## 10. Production considerations
For AWS security groups, prefer standalone `aws_vpc_security_group_ingress_rule` and `aws_vpc_security_group_egress_rule` resources where appropriate. Do not mix standalone rule resources with inline rules for the same security group. Inline rules are used here specifically to teach dynamic blocks. Restrict CIDRs to the required networks and avoid opening administrative ports to the internet.

## 11. Cleanup

```bash
terraform plan -destroy
terraform destroy
```

