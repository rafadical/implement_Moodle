# TODO: ajuste os valores no seu terraform.tfvars (copie de terraform.tfvars.example; ele fica fora do Git)

variable "aws_region" {
  description = "Região AWS. O Learner Lab só permite us-east-1."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Prefixo dos nomes e tags dos recursos."
  type        = string
  default     = "moodle"
}

variable "vpc_cidr" {
  description = "Bloco CIDR da VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "ssh_allowed_cidr" {
  description = "Único CIDR que pode acessar a EC2 por SSH (seu IP com /32)."
  type        = string

  validation {
    condition     = can(cidrhost(var.ssh_allowed_cidr, 0)) && var.ssh_allowed_cidr != "0.0.0.0/0"
    error_message = "Informe um CIDR válido e restrito (ex.: 203.0.113.10/32); 0.0.0.0/0 não é aceito."
  }
}

variable "instance_type" {
  description = "Tipo da EC2 do Moodle."
  type        = string
  default     = "t3.micro"
}

variable "instance_profile_name" {
  description = "Instance profile que já existe no Learner Lab (não criamos IAM)."
  type        = string
  default     = "LabInstanceProfile"
}

variable "key_name" {
  description = "Key pair para SSH (no Learner Lab: vockey). null = sem chave."
  type        = string
  default     = null
}

variable "repo_url" {
  description = "Repositório clonado pela EC2 no boot (o fork com o docker/ do Moodle)."
  type        = string
  default     = "https://github.com/rafadical/implement_Moodle.git"
}

variable "repo_branch" {
  description = "Branch clonada pela EC2."
  type        = string
  default     = "main"
}

variable "db_name" {
  description = "Nome do banco do Moodle no RDS."
  type        = string
  default     = "moodle"
}

variable "db_username" {
  description = "Usuário mestre do RDS."
  type        = string
  default     = "moodle"
}

variable "db_password" {
  description = "Senha mestre do RDS. Passe por terraform.tfvars ou TF_VAR_db_password; nunca no código."
  type        = string
  sensitive   = true

  validation {
    # Regras do RDS: 8 a 128 caracteres, sem / " @ e espaço
    condition     = length(var.db_password) >= 8 && length(var.db_password) <= 128 && !can(regex("[/\"@' ]", var.db_password))
    error_message = "A senha do banco precisa de 8 a 128 caracteres e não pode ter /, \", @, aspas simples nem espaço."
  }
}

variable "moodle_admin_password" {
  description = "Senha do usuário admin do Moodle. Passe por terraform.tfvars ou TF_VAR_moodle_admin_password."
  type        = string
  sensitive   = true

  validation {
    # Política padrão do Moodle: 8+ caracteres com minúscula, maiúscula, número e símbolo
    condition = (
      length(var.moodle_admin_password) >= 8 &&
      can(regex("[a-z]", var.moodle_admin_password)) &&
      can(regex("[A-Z]", var.moodle_admin_password)) &&
      can(regex("[0-9]", var.moodle_admin_password)) &&
      can(regex("[^A-Za-z0-9]", var.moodle_admin_password)) &&
      !can(regex("['\"]", var.moodle_admin_password))
    )
    error_message = "A senha do admin do Moodle precisa de 8+ caracteres com minúscula, maiúscula, número e símbolo (sem aspas)."
  }
}
