# TODO: (opcional) expor instance_class e allocated_storage como variáveis para ambientes maiores

variable "project_name" {
  type = string
}

variable "private_subnet_ids" {
  description = "Subnets privadas (2 AZs) do DB Subnet Group."
  type        = list(string)
}

variable "db_sg_id" {
  description = "Security group do RDS (sg-db)."
  type        = string
}

variable "db_name" {
  type = string
}

variable "db_username" {
  type = string
}

variable "db_password" {
  type      = string
  sensitive = true
}
