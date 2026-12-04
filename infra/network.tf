# Pick an Availability Zone in the region rather than hard-coding one.
data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true # gives instances public DNS names

  tags = { Name = "${var.project}-vpc" }
}

# The internet gateway is what lets traffic in and out of the VPC at all.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "${var.project}-igw" }
}

# One public subnet is enough for a single VM. A private subnet would only
# be useful with a NAT gateway (~$32/month) or a managed database, neither of
# which this project needs.
resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.public_subnet_cidr
  availability_zone = data.aws_availability_zones.available.names[0]

  # No automatic public IP: the instance gets a fixed Elastic IP instead (see compute.tf).
  map_public_ip_on_launch = false

  tags = { Name = "${var.project}-public" }
}

# A subnet is "public" because its route table sends 0.0.0.0/0 to the internet gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "${var.project}-public-rt" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
