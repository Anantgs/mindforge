terraform {
  backend "s3" {
    bucket    = "terraform-remote-state-bkt-1234345676"
    key       = "terraform.tfstate"
    region    = "us-east-1"
    use_lockfile   = true
  }
}
