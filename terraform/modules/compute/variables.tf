# TODO: (opcional) aceitar um AMI ID fixo para não mudar de imagem entre um apply e outro

variable "project_name" {
  type = string
}

variable "instance_type" {
  type = string
}

variable "subnet_id" {
  description = "Subnet pública da EC2."
  type        = string
}

variable "app_sg_id" {
  description = "Security group da EC2 (sg-app)."
  type        = string
}

variable "instance_profile_name" {
  description = "Instance profile existente (LabInstanceProfile no Learner Lab)."
  type        = string
}

variable "key_name" {
  type    = string
  default = null
}

variable "repo_url" {
  type = string
}

variable "repo_branch" {
  type = string
}

variable "db_host" {
  type = string
}

variable "db_port" {
  type = number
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

variable "moodle_admin_password" {
  type      = string
  sensitive = true
}
