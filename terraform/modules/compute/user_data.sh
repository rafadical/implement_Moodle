#!/bin/bash
# Boot da EC2 do Moodle (Amazon Linux 2023). Renderizado pelo Terraform com templatefile():
# as variáveis com chaves vêm do Terraform; as do shell são escritas sem chaves.
# Log completo em /var/log/moodle-user-data.log
#
# TODO: (opcional) guardar a senha no SSM Parameter Store em vez de recebê-la pelo user_data

set -euo pipefail
exec > >(tee -a /var/log/moodle-user-data.log) 2>&1
echo "== inicio: $(date -Is)"

# 1 GB de swap: o t3.micro tem 1 GB de RAM e a imagem compila extensões PHP
if [ ! -f /swapfile ]; then
  dd if=/dev/zero of=/swapfile bs=1M count=1024
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile swap swap defaults 0 0' >> /etc/fstab
fi

# Docker Engine (pacote do AL2023, versão 25+) e Docker Compose v2 como plugin do CLI
dnf install -y docker git
systemctl enable --now docker
COMPOSE_VERSION=v2.29.7
mkdir -p /usr/local/lib/docker/cli-plugins
curl -fsSL "https://github.com/docker/compose/releases/download/$COMPOSE_VERSION/docker-compose-linux-x86_64" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
docker version --format 'docker {{.Server.Version}}'
docker compose version

# Código do Moodle (Dockerfile e docker-compose.yml do repositório)
rm -rf /opt/moodle
git clone --depth 1 --branch "${repo_branch}" "${repo_url}" /opt/moodle
cd /opt/moodle/docker

# DNS público pelo IMDSv2
TOKEN=$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
PUBLIC_DNS=$(curl -fsS -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/public-hostname)

# .env com o banco do RDS (só root lê). Valores entre aspas simples: o Compose não interpreta $ dentro delas.
umask 077
cat > .env <<'ENV'
POSTGRES_DB='${db_name}'
POSTGRES_USER='${db_username}'
POSTGRES_PASSWORD='${db_password}'
MOODLE_DATABASE_HOST='${db_host}'
MOODLE_DATABASE_PORT_NUMBER='${db_port}'
MOODLE_DATABASE_NAME='${db_name}'
MOODLE_DATABASE_USER='${db_username}'
MOODLE_DATABASE_PASSWORD='${db_password}'
MOODLE_USERNAME='admin'
MOODLE_PASSWORD='${moodle_admin_password}'
MOODLE_SITE_NAME='Moodle Challenge'
ENV
umask 022

# Só o serviço moodle: o banco é o RDS, então o contêiner "db" local não sobe (--no-deps)
docker compose up -d --build --no-deps moodle

echo "== aguardando o Apache"
for _ in $(seq 1 60); do
  curl -fsS -o /dev/null http://localhost/ && break
  sleep 10
done

# Instalação do Moodle pela linha de comando (só na primeira vez: depois o config.php já existe)
if ! docker compose exec -T moodle test -f /var/www/html/config.php; then
  echo "== instalando o Moodle no RDS"
  docker compose exec -T -u www-data moodle php /var/www/html/admin/cli/install.php \
    --non-interactive --agree-license --lang=en \
    --wwwroot="http://$PUBLIC_DNS" --dataroot=/var/moodledata \
    --dbtype=pgsql --dbhost='${db_host}' --dbport='${db_port}' --dbname='${db_name}' \
    --dbuser='${db_username}' --dbpass='${db_password}' \
    --fullname='Moodle Challenge' --shortname='moodle' \
    --adminuser=admin --adminpass='${moodle_admin_password}' --adminemail=admin@example.com
  # O DNS público muda quando o Lab é religado: o Moodle passa a usar o host da requisição
  docker compose exec -T moodle sed -i \
    "s|^\$CFG->wwwroot .*|\$CFG->wwwroot   = 'http://' . (\$_SERVER['HTTP_HOST'] ?? '$PUBLIC_DNS');|" \
    /var/www/html/config.php
fi

echo "== fim: $(date -Is) - Moodle em http://$PUBLIC_DNS"
