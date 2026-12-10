# TODO: (opcional) exportar os IDs das route tables se outro módulo precisar adicionar rotas

output "vpc_id" {
  value = aws_vpc.this.id
}

output "public_subnet_ids" {
  value = aws_subnet.publica[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.privada[*].id
}

output "app_sg_id" {
  value = aws_security_group.app.id
}

output "db_sg_id" {
  value = aws_security_group.db.id
}
