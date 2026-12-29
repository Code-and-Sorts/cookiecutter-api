data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}

resource "aws_vpc" "api" {
  cidr_block           = var.network.address_space
  enable_dns_hostnames = true
  tags                 = { Name = local.prefix }
}

resource "aws_default_security_group" "locked" {
  vpc_id = aws_vpc.api.id
}

resource "aws_subnet" "api" {
  count = 2

  vpc_id            = aws_vpc.api.id
  availability_zone = data.aws_availability_zones.available.names[count.index]
  cidr_block        = cidrsubnet(var.network.address_space, 1, count.index)
  tags              = { Name = "${local.prefix}-${count.index}" }
}

resource "aws_route_table" "api" {
  vpc_id = aws_vpc.api.id
  tags   = { Name = local.prefix }
}

resource "aws_route_table_association" "api" {
  count = length(aws_subnet.api)

  subnet_id      = aws_subnet.api[count.index].id
  route_table_id = aws_route_table.api.id
}

resource "aws_vpc_endpoint" "database" {
  vpc_id          = aws_vpc.api.id
  service_name    = "com.amazonaws.${var.region}.dynamodb"
  route_table_ids = [aws_route_table.api.id]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = local.table_actions
      Resource  = local.table_arns
      Condition = { ArnEquals = { "aws:PrincipalArn" = aws_iam_role.function.arn } }
    }]
  })
}

resource "aws_security_group" "function" {
  name_prefix = "${local.prefix}-"
  description = "Lambda outbound access to DynamoDB"
  vpc_id      = aws_vpc.api.id

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_egress_rule" "database" {
  security_group_id = aws_security_group.function.id
  description       = "HTTPS to the regional DynamoDB service"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = aws_vpc_endpoint.database.prefix_list_id
}
