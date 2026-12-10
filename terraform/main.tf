# Raiz: liga os três módulos. A ordem de dependência sai das referências:
# networking -> database (subnets privadas + sg-db) -> compute (endereço do RDS no user_data).

# TODO: (opcional) mover o estado para S3 + DynamoDB quando houver mais de uma pessoa aplicando
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
    }
  }
}

module "networking" {
  source = "./modules/networking"

  project_name     = var.project_name
  vpc_cidr         = var.vpc_cidr
  ssh_allowed_cidr = var.ssh_allowed_cidr
}

module "database" {
  source = "./modules/database"

  project_name       = var.project_name
  private_subnet_ids = module.networking.private_subnet_ids
  db_sg_id           = module.networking.db_sg_id
  db_name            = var.db_name
  db_username        = var.db_username
  db_password        = var.db_password
}

module "compute" {
  source = "./modules/compute"

  project_name          = var.project_name
  instance_type         = var.instance_type
  subnet_id             = module.networking.public_subnet_ids[0]
  app_sg_id             = module.networking.app_sg_id
  instance_profile_name = var.instance_profile_name
  key_name              = var.key_name
  repo_url              = var.repo_url
  repo_branch           = var.repo_branch

  db_host     = module.database.db_host
  db_port     = module.database.db_port
  db_name     = module.database.db_name
  db_username = module.database.db_username
  db_password = module.database.db_password

  moodle_admin_password = var.moodle_admin_password
}
