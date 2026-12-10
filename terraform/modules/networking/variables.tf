# TODO: (opcional) parametrizar a quantidade de AZs se a região tiver mais de duas disponíveis

variable "project_name" {
  description = "Prefixo dos nomes dos recursos."
  type        = string
}

variable "vpc_cidr" {
  description = "Bloco CIDR da VPC (as subnets /24 saem dele)."
  type        = string
}

variable "ssh_allowed_cidr" {
  description = "CIDR liberado para SSH no sg-app."
  type        = string

  # Repete a regra da raiz: o módulo também recusa SSH aberto se for usado sozinho
  validation {
    condition     = can(cidrhost(var.ssh_allowed_cidr, 0)) && var.ssh_allowed_cidr != "0.0.0.0/0"
    error_message = "ssh_allowed_cidr precisa ser um CIDR válido e restrito; 0.0.0.0/0 não é aceito."
  }
}
