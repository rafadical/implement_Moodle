# TODO: (opcional) exportar outros dados úteis, como o ID da VPC, se for usar em outro projeto

output "public_ip" {
  description = "IP público da EC2 (muda se a instância for parada e religada)."
  value       = module.compute.public_ip
}

output "public_dns" {
  description = "DNS público da EC2."
  value       = module.compute.public_dns
}

output "moodle_url" {
  description = "Endereço do Moodle (o boot leva alguns minutos para compilar a imagem e instalar)."
  value       = "http://${module.compute.public_dns}"
}

output "rds_endpoint" {
  description = "Endereço do RDS (só acessível de dentro da VPC, pela EC2)."
  value       = module.database.db_host
}
