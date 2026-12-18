### Now change the variable 

```
variable "server_names" {
  default = ["api", "cron"]
}
```

![alt text](image.png)

### How for_each solves this

```

variable "server_names" {
  default = ["api", "worker", "cron"]
}

resource "aws_instance" "servers" {
  for_each = toset(var.server_names)

  ami           = "ami-xxxxxxxx"
  instance_type = "t2.micro"

  tags = {
    Name = each.key
  }
}

```

![alt text](image-1.png)
