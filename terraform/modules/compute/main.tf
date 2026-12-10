# EC2 do Moodle: Amazon Linux 2023 na subnet pública. No boot, o user_data.sh instala o Docker,
# clona o repositório, aponta o Moodle para o RDS e instala o site.

# TODO: (opcional) trocar por Launch Template + Auto Scaling Group atrás de um ALB em produção

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

# O Learner Lab não deixa criar IAM: só lemos o instance profile que já existe
data "aws_iam_instance_profile" "lab" {
  name = var.instance_profile_name
}

resource "aws_instance" "moodle" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  vpc_security_group_ids = [var.app_sg_id]
  iam_instance_profile   = data.aws_iam_instance_profile.lab.name
  key_name               = var.key_name

  associate_public_ip_address = true

  # A imagem do Moodle é compilada na própria EC2: 8 GB (padrão) não bastam
  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  # IMDSv2 obrigatório (o user_data usa token para ler o DNS público)
  metadata_options {
    http_tokens = "required"
  }

  user_data = templatefile("${path.module}/user_data.sh", {
    repo_url              = var.repo_url
    repo_branch           = var.repo_branch
    db_host               = var.db_host
    db_port               = var.db_port
    db_name               = var.db_name
    db_username           = var.db_username
    db_password           = var.db_password
    moodle_admin_password = var.moodle_admin_password
  })
  # Mudou o script ou a senha: recria a instância para o boot rodar de novo
  user_data_replace_on_change = true

  tags = { Name = "${var.project_name}-ec2" }
}
