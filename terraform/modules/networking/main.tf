# Rede do Moodle: VPC com 2 subnets públicas e 2 privadas em AZs diferentes,
# saída para a internet só nas públicas e os dois security groups.

# TODO: (opcional) NAT Gateway se algum recurso da subnet privada precisar sair para a internet

data "aws_availability_zones" "disponiveis" {
  state = "available"
}

locals {
  # Duas primeiras AZs da região (us-east-1a e us-east-1b no Learner Lab)
  azs = slice(data.aws_availability_zones.disponiveis.names, 0, 2)
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true # dá DNS público à EC2 e resolve o endpoint do RDS

  tags = { Name = "${var.project_name}-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "${var.project_name}-igw" }
}

# Públicas: 10.0.1.0/24 e 10.0.2.0/24
resource "aws_subnet" "publica" {
  count = 2

  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index + 1)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = true

  tags = { Name = "${var.project_name}-publica-${local.azs[count.index]}" }
}

# Privadas: 10.0.11.0/24 e 10.0.12.0/24 (o DB Subnet Group exige 2 AZs)
resource "aws_subnet" "privada" {
  count = 2

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 11)
  availability_zone = local.azs[count.index]

  tags = { Name = "${var.project_name}-privada-${local.azs[count.index]}" }
}

resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.project_name}-rt-publica" }
}

resource "aws_route_table_association" "publica" {
  count = 2

  subnet_id      = aws_subnet.publica[count.index].id
  route_table_id = aws_route_table.publica.id
}

# Tabela própria das privadas, só com a rota local: deixa claro que elas não saem para a internet
resource "aws_route_table" "privada" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "${var.project_name}-rt-privada" }
}

resource "aws_route_table_association" "privada" {
  count = 2

  subnet_id      = aws_subnet.privada[count.index].id
  route_table_id = aws_route_table.privada.id
}

# sg-app (EC2). A AWS não aceita nome de SG começando com "sg-", por isso o prefixo do projeto.
resource "aws_security_group" "app" {
  name        = "${var.project_name}-sg-app"
  description = "EC2 do Moodle: HTTP aberto, SSH so do IP do aluno"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "HTTP do Moodle"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH restrito"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_allowed_cidr]
  }

  egress {
    description = "Saida livre (pacotes, imagens Docker, git clone)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "sg-app" }
}

# sg-db (RDS): 5432 só a partir do sg-app; nenhuma origem por CIDR
resource "aws_security_group" "db" {
  name        = "${var.project_name}-sg-db"
  description = "RDS do Moodle: PostgreSQL so a partir do sg-app"
  vpc_id      = aws_vpc.this.id

  ingress {
    description     = "PostgreSQL vindo da EC2"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.app.id]
  }

  tags = { Name = "sg-db" }
}
