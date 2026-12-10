# Parâmetros de conexão consumidos pelo módulo compute.
# TODO: (opcional) usar o Secrets Manager para a senha em vez de passá-la por variável

output "db_host" {
  value = aws_db_instance.this.address
}

output "db_port" {
  value = aws_db_instance.this.port
}

output "db_name" {
  value = aws_db_instance.this.db_name
}

output "db_username" {
  value = aws_db_instance.this.username
}

output "db_password" {
  value     = aws_db_instance.this.password
  sensitive = true
}
