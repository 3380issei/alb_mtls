terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.31"
    }
    http = {
      source  = "hashicorp/http"
      version = ">= 3.4"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.6"
    }
  }
}

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile
}

resource "random_id" "suffix" {
  byte_length = 3
}

data "aws_availability_zones" "available" {
  state = "available"
}

data "http" "my_ip" {
  count = var.allowed_cidr == null ? 1 : 0
  url   = "https://checkip.amazonaws.com/"
}

locals {
  name         = "${var.name_prefix}-${random_id.suffix.hex}"
  azs          = slice(data.aws_availability_zones.available.names, 0, 2)
  allowed_cidr = var.allowed_cidr != null ? var.allowed_cidr : "${chomp(data.http.my_ip[0].response_body)}/32"
}

# --- Network (アカウント固有の既存 VPC は使わない) ---

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = local.name
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = local.name
  }
}

resource "aws_subnet" "public" {
  count = 2

  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "${local.name}-public-${count.index}"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${local.name}-public"
  }
}

resource "aws_route_table_association" "public" {
  count = 2

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# --- S3: CA certificate bundle ---

resource "aws_s3_bucket" "ca_bundle" {
  bucket_prefix = "${var.name_prefix}-ca-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "ca_bundle" {
  bucket = aws_s3_bucket.ca_bundle.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "ca_bundle" {
  bucket = aws_s3_bucket.ca_bundle.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_object" "ca_bundle" {
  bucket = aws_s3_bucket.ca_bundle.id
  key    = "certs/ca.crt"
  source = "${path.module}/certs/ca.crt"
  etag   = filemd5("${path.module}/certs/ca.crt")

  depends_on = [aws_s3_bucket_versioning.ca_bundle]
}

# --- ALB Trust Store ---
# 登録するのはクライアント証明書そのものではなく、発行元 CA。

resource "aws_lb_trust_store" "this" {
  name = local.name

  ca_certificates_bundle_s3_bucket         = aws_s3_bucket.ca_bundle.id
  ca_certificates_bundle_s3_key            = aws_s3_object.ca_bundle.key
  ca_certificates_bundle_s3_object_version = aws_s3_object.ca_bundle.version_id
}

# --- Security Group ---

resource "aws_security_group" "alb" {
  name_prefix = "${var.name_prefix}-"
  description = "ALB mTLS lab"
  vpc_id      = aws_vpc.this.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [local.allowed_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# --- ACM: HTTPS 用サーバー証明書 ---
# 各自が生成した自己署名証明書をインポートする。クライアント証明書とは別物。
# curl では -k でサーバー検証をスキップする。

resource "aws_acm_certificate" "server" {
  private_key      = file("${path.module}/certs/server.key")
  certificate_body = file("${path.module}/certs/server.crt")
}

# --- ALB ---

resource "aws_lb" "this" {
  name               = local.name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  depends_on = [aws_internet_gateway.this]
}

# --- HTTPS Listener with mTLS ---

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  certificate_arn   = aws_acm_certificate.server.arn
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"

  mutual_authentication {
    mode            = "verify"
    trust_store_arn = aws_lb_trust_store.this.arn
  }

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "mTLS success!"
      status_code  = "200"
    }
  }
}
