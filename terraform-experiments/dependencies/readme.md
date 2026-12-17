# Terraform Dependencies --- Hands-on Lab

## Learning objectives

-   Understand implicit and explicit dependencies.
-   Observe parallel execution and reverse destruction order.
-   Visualize the dependency graph.

## Prerequisites

Terraform, AWS credentials, and permissions to create EC2, VPC, subnet and S3 resources. Use a sandbox account. Resources may incur charges.

## Lab 1 --- Implicit dependencies

Create a directory named `implicit-dependencies` and add `main.tf`:

``` hcl
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

data "aws_ami" "linux" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-x86_64"]
  }
}

resource "aws_instance" "server" {
  ami           = data.aws_ami.linux.id
  instance_type = "t3.micro"
  subnet_id     = aws_subnet.demo.id
  tags = {
    Name = "dependency-demo"
  }
}

resource "aws_subnet" "demo" {
  vpc_id     = aws_vpc.demo.id
  cidr_block = "10.0.1.0/24"
}

resource "aws_vpc" "demo" {
  cidr_block = "10.0.0.0/16"
}
```

Run:

``` bash
terraform init
terraform fmt
terraform validate
terraform plan
terraform apply
```

Although EC2 appears first in the file, Terraform creates the VPC before the subnet, and the subnet before EC2. The AMI lookup is also a dependency of EC2.

``` text
VPC --> Subnet --> EC2
AMI data source --> EC2
```

The instance is in an isolated subnet; internet connectivity and SSH are not part of this lab.

## Lab 2 --- Explicit dependencies

In the same directory, add `bucket.tf`:

``` hcl
resource "aws_s3_bucket" "demo" {
  bucket_prefix = "tf-dependency-lab-"
}
```

Add the following argument inside the existing EC2 resource:

``` hcl
depends_on = [aws_s3_bucket.demo]
```

Now the bucket must be created before EC2, even though EC2 does not consume any bucket attributes. This is useful for hidden dependencies, such as an application requiring a bucket to exist at startup. It does not configure application access or guarantee application readiness.

To observe creation order from scratch, first destroy Lab 1 resources before adding the bucket and dependency, then run `terraform plan` and `terraform apply` again. If EC2 already exists, adding `depends_on` alone does not recreate it.

``` text
VPC --> Subnet --+
                 +--> EC2
S3 bucket -------+
```

Without the explicit dependency, bucket creation and the EC2 dependency chain can proceed concurrently. With it, EC2 waits for both branches.

## Lab 3 --- Visualize the graph

``` bash
terraform graph
terraform graph | dot -Tpng > graph.png
```

The second command requires Graphviz. Terraform graph arrows represent dependency relationships and may point in the opposite direction to the creation-order illustrations above.

## Comparison

  Feature                  Implicit                       Explicit
  ------------------------ ------------------------------ ------------------------------
  Mechanism                Resource attribute reference   `depends_on`
  Automatically inferred   Yes                            No
  Preferred                Yes                            Only for hidden dependencies
  Example                  Subnet references VPC ID       EC2 waits for S3

## Interview questions

**Does Terraform execute resources in file order?** No. It uses a directed acyclic graph (DAG).

**Can independent resources be created in parallel?** Yes, subject to execution and provider constraints.

**When should you use `depends_on`?** When a dependency cannot be inferred through normal references.

**What happens with circular dependencies?** Terraform reports a cycle error. Refactor the references to break the cycle.

**What happens during destruction?** Dependents are generally destroyed before their dependencies. EC2 is destroyed before its subnet and VPC.

## Cleanup

``` bash
terraform plan -destroy
terraform destroy
```

Review the plan before confirming. Keep the S3 bucket empty so it can be deleted. Verify that the lab resources are removed from AWS.

## Production notes

Prefer implicit dependencies. Excessive `depends_on` can reduce parallelism and make plans more conservative. Separate state configurations do not share an automatic resource dependency graph. Pin approved AMIs in production to avoid unexpected instance replacements when a new AMI appears.

