#!/usr/bin/env bash
# Point the SSH security group rule at this machine's current public IP.
# Home ISPs change the public IP from time to time; the SSH rule only allows
# one /32, so after a change SSH times out until the rule is updated.
# Usage: ./update-ssh-ip.sh   (run from anywhere; shows the plan and asks before applying)
set -euo pipefail
cd "$(dirname "$0")"

current="$(curl -fsS https://checkip.amazonaws.com)/32"
allowed="$(sed -n 's/^ssh_allowed_cidr *= *"\(.*\)"/\1/p' terraform.tfvars)"

if [ "$current" = "$allowed" ]; then
  echo "SSH rule already allows $current"
  exit 0
fi

echo "Public IP changed: $allowed -> $current"
sed -i "s#^ssh_allowed_cidr *=.*#ssh_allowed_cidr = \"$current\"#" terraform.tfvars

# -target limits the change to the SSH rule only; Terraform still prints the plan and asks for "yes".
terraform apply -target=aws_vpc_security_group_ingress_rule.ssh
