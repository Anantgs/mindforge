#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [ -e secrets.auto.tfvars.json ]; then
  echo 'Using existing local secrets.auto.tfvars.json.'
  exit 0
fi
umask 077
python3 -c 'import json,secrets,string; alphabet=string.ascii_letters+string.digits; generate=lambda n: "".join(secrets.choice(alphabet) for _ in range(n)); json.dump({"db_password":generate(32),"flask_secret_key":generate(48)},open("secrets.auto.tfvars.json","x"))'
echo 'Created secrets.auto.tfvars.json; keep it private and back it up securely.'
