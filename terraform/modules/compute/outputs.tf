# TODO: (opcional) exportar o ID da AMI usada, para registrar a versão do sistema

output "public_ip" {
  value = aws_instance.moodle.public_ip
}

output "public_dns" {
  value = aws_instance.moodle.public_dns
}

output "instance_id" {
  value = aws_instance.moodle.id
}
