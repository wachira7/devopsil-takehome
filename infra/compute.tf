# Latest Ubuntu 24.04 LTS image, looked up from Canonical's official public
# SSM parameter instead of hard-coding an AMI ID (which differs per region).
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_key_pair" "operator" {
  key_name   = "${var.project}-key"
  public_key = file(pathexpand(var.public_key_path)) # public half only; the private key never leaves the laptop
}

resource "aws_instance" "web" {
  ami                    = data.aws_ssm_parameter.ubuntu.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.web.id]
  key_name               = aws_key_pair.operator.key_name
  iam_instance_profile   = aws_iam_instance_profile.web.name # changed in place, no rebuild

  # cloud-init runs this once, on first boot.
  user_data = file("${path.module}/cloud-init.yaml")
  # Rebuild the instance if cloud-init changes, since it would not re-run on an existing one.
  user_data_replace_on_change = true

  # Require IMDSv2 (session tokens) for the instance metadata service. This
  # blocks the classic SSRF attack where a bug in the app is used to fetch
  # credentials from http://169.254.169.254.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  tags = { Name = "${var.project}-web" }

  # The SSM parameter always points at Canonical's newest image. Without this,
  # every new Ubuntu release would make `terraform plan` replace the instance
  # (wiping what's deployed on it). Patching happens via apt instead.
  lifecycle {
    ignore_changes = [ami]
  }

  # Without a route to the internet gateway, cloud-init cannot download packages on first boot.
  depends_on = [aws_route_table_association.public]
}

# Static public IP that survives instance stop/start.
resource "aws_eip" "web" {
  domain   = "vpc"
  instance = aws_instance.web.id

  tags = { Name = "${var.project}-eip" }

  # An Elastic IP only works once the VPC has an internet gateway.
  depends_on = [aws_internet_gateway.main]
}
