# Security groups are stateful: replies to allowed traffic are let back in
# automatically, so only the connections that are *started* need rules.
resource "aws_security_group" "web" {
  name        = "${var.project}-web-sg"
  description = "SSH from the operator IP, HTTP from anywhere"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project}-web-sg" }
}

# SSH only from one address range (validated in variables.tf to never be 0.0.0.0/0).
resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.web.id
  description       = "SSH from operator IP only"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.ssh_allowed_cidr
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.web.id
  description       = "HTTP from anywhere (public website)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

# Outbound is limited to HTTP/HTTPS (package installs, Docker image pulls)
# instead of "all traffic". DNS and NTP to the AWS-provided resolvers are
# not filtered by security groups, so they still work.
resource "aws_vpc_security_group_egress_rule" "http_out" {
  security_group_id = aws_security_group.web.id
  description       = "HTTP out (Ubuntu apt mirrors)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "https_out" {
  security_group_id = aws_security_group.web.id
  description       = "HTTPS out (Docker registries, AWS APIs)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

# Task 7: Alertmanager sends alert emails through smtp.gmail.com on port 587
# (mail submission, upgraded to TLS with STARTTLS). Any address, because
# Gmail's mail servers sit behind many changing IPs. Outbound only: nothing
# new can connect in, and a mail server on 587 still requires a login.
# Chosen over publishing to SNS, which would need the metadata hop limit
# raised to 2 and so hand the VM's IAM role to every container.
resource "aws_vpc_security_group_egress_rule" "smtp_submission_out" {
  security_group_id = aws_security_group.web.id
  description       = "SMTP submission out (Alertmanager to smtp.gmail.com)"
  ip_protocol       = "tcp"
  from_port         = 587
  to_port           = 587
  cidr_ipv4         = "0.0.0.0/0"
}
