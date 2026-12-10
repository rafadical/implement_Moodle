# Design de Arquitetura — Moodle na AWS

**Aluno:** Rafael Nogueira Maruca · **RA:** 6322006 · **Região:** `us-east-1` (AWS Academy Learner Lab)

---

## Visão Geral

A solução publica o Moodle 4.1 na AWS com Terraform. Uma instância EC2 em subnet pública roda o Moodle em contêiner Docker (a mesma imagem do ambiente local, `docker/Dockerfile`), e os dados ficam num RDS PostgreSQL 15 em subnets privadas, sem acesso pela internet.

O Terraform é dividido em três módulos, ligados pela raiz (`terraform/main.tf`):

- **`networking`**: VPC `10.0.0.0/16`, 2 subnets públicas e 2 privadas em duas AZs, Internet Gateway, route tables e os security groups `sg-app` e `sg-db`;
- **`database`**: DB Subnet Group nas subnets privadas e o RDS PostgreSQL 15 (`db.t3.micro`), com os dados de conexão como outputs;
- **`compute`**: a EC2 (`t3.micro`, Amazon Linux 2023) com o `LabInstanceProfile` e o `user_data.sh`, que recebe os outputs do `database`.

No boot, o `user_data.sh` instala o Docker Engine e o Docker Compose v2, clona este repositório, grava um `.env` apontando para o endpoint do RDS e sobe só o serviço `moodle` do `docker-compose.yml` (o contêiner `db` local não sobe na nuvem). Em seguida instala o Moodle pela linha de comando (`admin/cli/install.php`), então o site já abre pronto, sem o assistente web.

As decisões seguem as restrições do Learner Lab: nada de IAM (o instance profile é lido por data source), Route 53, ACM ou CloudFront. Por isso o acesso é por HTTP na porta 80, pelo DNS público da EC2.

## Diagrama de Arquitetura

```mermaid
flowchart TB
    U["Usuário (navegador)"] -->|"HTTP :80"| IGW

    subgraph AWS["AWS us-east-1"]
      subgraph VPC["VPC 10.0.0.0/16"]
        IGW["Internet Gateway"]
        RTP["Route Table pública<br/>0.0.0.0/0 → IGW"]

        subgraph AZA["us-east-1a"]
          PUBA["Subnet pública 10.0.1.0/24"]
          PRIA["Subnet privada 10.0.11.0/24"]
        end
        subgraph AZB["us-east-1b"]
          PUBB["Subnet pública 10.0.2.0/24<br/>(reserva)"]
          PRIB["Subnet privada 10.0.12.0/24"]
        end

        subgraph SGAPP["sg-app: 80 de 0.0.0.0/0 · 22 só do IP do aluno"]
          EC2["EC2 t3.micro · Amazon Linux 2023<br/>Docker + contêiner Moodle 4.1<br/>LabInstanceProfile"]
        end
        subgraph SGDB["sg-db: 5432 só a partir do sg-app"]
          RDS[("RDS PostgreSQL 15<br/>db.t3.micro · 20 GB gp3<br/>publicly_accessible = false")]
        end
        DBSG["DB Subnet Group<br/>(privadas das 2 AZs)"]
      end
    end

    IGW --> RTP --> PUBA
    PUBA --- EC2
    EC2 -->|"PostgreSQL :5432"| RDS
    RDS -.- DBSG
    DBSG -.- PRIA
    DBSG -.- PRIB
```

Versão em texto (o mesmo desenho):

```
Internet ──HTTP:80──► Internet Gateway ──► Route Table pública (0.0.0.0/0 → IGW)
                                                │
 VPC 10.0.0.0/16                                ▼
 ┌─ us-east-1a ───────────────────────┐  ┌─ us-east-1b ──────────────────┐
 │ Subnet pública 10.0.1.0/24         │  │ Subnet pública 10.0.2.0/24    │
 │  [sg-app] EC2 t3.micro + Docker    │  │  (reserva, sem recursos)      │
 │          Moodle 4.1 (porta 80)     │  │                               │
 │              │ 5432                │  │                               │
 │              ▼                     │  │                               │
 │ Subnet privada 10.0.11.0/24        │  │ Subnet privada 10.0.12.0/24   │
 │  [sg-db] RDS PostgreSQL 15         │  │  (2ª AZ do DB Subnet Group)   │
 └────────────────────────────────────┘  └───────────────────────────────┘
```

Fluxo: navegador → Internet Gateway → EC2 (porta 80, contêiner Moodle) → RDS (porta 5432, rede privada). A resposta volta pelo mesmo caminho. O RDS nunca é alcançado de fora da VPC.

## Decisões de Design

| Componente | Escolha | Justificativa |
|---|---|---|
| Tipo de instância EC2 | `t3.micro` | Pedido no enunciado da prova e o menor custo no Lab. Com 1 GB de RAM, o `user_data.sh` cria 1 GB de swap para compilar a imagem e rodar o Moodle sem faltar memória. O tipo é a variável `instance_type`, então dá para subir para `t3.medium` sem mudar código. |
| Engine do banco de dados | RDS PostgreSQL 15 | Mesma versão do ambiente local (`postgres:15`), então o que funciona no Docker funciona na nuvem. O RDS cuida de backup, patches e disco. |
| Classe da instância RDS | `db.t3.micro` | Menor classe disponível; suficiente para o uso de estudo e economiza o crédito do Lab. |
| AMI da EC2 | Amazon Linux 2023 | Imagem mantida pela AWS, com Docker no repositório oficial (`dnf install docker`). A AMI mais recente é buscada por data source, sem ID fixo no código. |
| Topologia de rede | 2 subnets públicas + 2 privadas, em 2 AZs | A EC2 fica na pública para receber HTTP. O RDS fica nas privadas por segurança, e o DB Subnet Group exige 2 AZs. A segunda pública deixa a rede pronta para um balanceador. |
| Acesso IAM na EC2 | `LabInstanceProfile` via data source | O Learner Lab proíbe criar roles e instance profiles. O data source só lê o perfil que já existe; o `terraform apply` não cria nada de IAM. |
| Instalação do Moodle | `install.php` pela linha de comando no boot | O site sobe pronto no RDS, sem passar pelo assistente web. O `wwwroot` usa o host da requisição, então o site continua abrindo quando o Lab é religado e o DNS público da EC2 muda. |
| Segredos | Variáveis `sensitive` no Terraform | As senhas vêm de `terraform.tfvars` (fora do Git) ou `TF_VAR_*`. Elas têm validação (tamanho e caracteres aceitos pelo RDS e pelo Moodle) e não aparecem no código nem na saída do plan. |
| Estado do Terraform | Local (padrão) | Uma pessoa aplica por vez neste desafio. Backend S3 + DynamoDB fica como evolução (ver Escalabilidade). |

## Componentes

### VPC

- `aws_vpc.this`, CIDR `10.0.0.0/16`, região `us-east-1`.
- `enable_dns_support` e `enable_dns_hostnames` ligados: a EC2 ganha DNS público e o endpoint do RDS resolve dentro da VPC.

### Subnets

| Nome | Tipo | CIDR | AZ | Hospeda |
|---|---|---|---|---|
| `moodle-publica-us-east-1a` | Pública (`map_public_ip_on_launch`) | `10.0.1.0/24` | us-east-1a | EC2 do Moodle |
| `moodle-publica-us-east-1b` | Pública | `10.0.2.0/24` | us-east-1b | Reserva (futuro balanceador ou 2ª EC2) |
| `moodle-privada-us-east-1a` | Privada | `10.0.11.0/24` | us-east-1a | RDS (DB Subnet Group) |
| `moodle-privada-us-east-1b` | Privada | `10.0.12.0/24` | us-east-1b | 2ª AZ exigida pelo DB Subnet Group |

Os CIDRs saem de `cidrsubnet(var.vpc_cidr, 8, n)`. Trocar o CIDR da VPC recalcula todas as subnets.

### Internet Gateway e Route Table

- `aws_internet_gateway.this`, ligado à VPC.
- **Route table pública**: rota `0.0.0.0/0 → IGW`, associada às 2 subnets públicas.
- **Route table privada**: só a rota local da VPC, associada às 2 subnets privadas. Sem NAT e sem IGW, as privadas não saem nem recebem tráfego da internet.

### Security Group — EC2

`moodle-sg-app` (tag `sg-app`). O nome não pode começar com `sg-`: a AWS reserva esse prefixo.

| Direção | Porta | Origem/Destino | Motivo |
|---|---|---|---|
| Entrada | 80/TCP | `0.0.0.0/0` | Acesso público ao Moodle |
| Entrada | 22/TCP | `var.ssh_allowed_cidr` (IP do aluno /32) | Administração. A variável recusa `0.0.0.0/0`. |
| Saída | Todas | `0.0.0.0/0` | Pacotes do `dnf`, imagens Docker, `git clone` e conexão ao RDS |

### Security Group — RDS

`moodle-sg-db` (tag `sg-db`):

| Direção | Porta | Origem | Motivo |
|---|---|---|---|
| Entrada | 5432/TCP | **Security group `sg-app`** (não um CIDR) | Só a EC2 do Moodle fala com o banco |

Não há outra regra de entrada: qualquer origem fora do `sg-app` é bloqueada.

### Instância EC2

| Item | Valor |
|---|---|
| Tipo | `t3.micro` (variável `instance_type`) |
| AMI | Amazon Linux 2023 x86_64 mais recente (`data "aws_ami"`) |
| Subnet | Pública `10.0.1.0/24` (us-east-1a), com IP público |
| Security group | `sg-app` |
| IAM | `iam_instance_profile = "LabInstanceProfile"`, lido por `data "aws_iam_instance_profile"` |
| Key pair | Opcional (`key_name`, ex.: `vockey` do Lab); sem chave por padrão |
| Disco | 20 GB gp3 criptografado (a imagem é compilada na própria EC2) |
| Metadados | IMDSv2 obrigatório (`http_tokens = "required"`) |
| Outputs | `public_ip`, `public_dns` (mais `moodle_url` na raiz) |

O `user_data.sh` faz, no boot:
1. Cria 1 GB de swap.
2. Instala o Docker Engine e o Compose v2.
3. Clona o repositório.
4. Grava o `.env` com o RDS, legível só pelo root.
5. Roda `docker compose up -d --build --no-deps moodle`.
6. Roda o `install.php` do Moodle.

O log fica em `/var/log/moodle-user-data.log`.

### RDS PostgreSQL

| Item | Valor |
|---|---|
| Engine | PostgreSQL 15 (`engine_version = "15"`, versão menor escolhida pela AWS) |
| Classe | `db.t3.micro` |
| Armazenamento | 20 GB gp3, criptografado |
| Multi-AZ | Não (custo do Lab) |
| `publicly_accessible` | `false` |
| Subnet group | `moodle-db-subnets`, com as 2 subnets privadas (us-east-1a e us-east-1b) |
| Credenciais | `db_username` e `db_password` (sensível) vindos de variáveis |
| Backup | 1 dia; sem snapshot final e sem trava de exclusão (ambiente de estudo) |
| Outputs | `db_host`, `db_port`, `db_name`, `db_username`, `db_password` (sensível). O módulo `compute` usa esses valores. |

## Segurança

- **Isolamento de rede.**
  - O RDS fica em subnets privadas, sem rota para a internet e com `publicly_accessible = false`.
  - O endpoint só resolve para um IP privado, alcançável de dentro da VPC.
- **Menor privilégio nos security groups.**
  - A porta 5432 aceita conexões só do security group da EC2. Mesmo outra máquina dentro da VPC não alcança o banco.
  - Na EC2, só as portas 80 e 22 ficam abertas, e o SSH vale só para um CIDR.
  - A variável `ssh_allowed_cidr` não tem valor padrão e recusa `0.0.0.0/0`.
- **Credenciais fora do código.**
  - As senhas do banco e do admin do Moodle são variáveis `sensitive`, sem valor padrão, e aparecem como `(sensitive value)` no plan.
  - Os valores ficam em `terraform.tfvars`, coberto pelo `.gitignore` (`*.tfvars`), ou em `TF_VAR_*`.
  - Só `terraform.tfvars.example`, sem segredos, vai para o Git.
  - Na EC2, o `.env` é criado com `umask 077`, legível só pelo root.
  - No ambiente local, o `docker/.env` também fica fora do Git.
- **Pipeline sem segredos fixos.**
  - O `terraform-plan.yml` autentica com os secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` e `AWS_SESSION_TOKEN` do repositório.
  - Como o plan não aplica nada, as senhas do plano são geradas na hora e mascaradas no log.
- **IAM do Lab.**
  - Nenhum `aws_iam_role`, `aws_iam_user` ou `aws_iam_instance_profile` é criado.
  - O `LabInstanceProfile` existente é só lido por data source.
- **Outros cuidados.**
  - IMDSv2 obrigatório na EC2, o que protege contra roubo de credenciais por SSRF.
  - Discos da EC2 e do RDS criptografados.
  - O `.gitignore` cobre `.env`, `*.tfvars`, `*.tfstate`, `.terraform/`, `*.pem` e `*.key`.

## Escalabilidade

**Limites atuais (escolhidos pelo custo e pelas restrições do Learner Lab):**
- Uma única EC2 `t3.micro` numa única AZ. Se a AZ ou a instância cair, o site cai.
- O RDS `db.t3.micro` é single-AZ.
- O `moodledata` (arquivos enviados) fica num volume Docker da própria EC2, então não dá para ter duas EC2 dividindo os arquivos.
- Sem HTTPS: ACM e CloudFront são bloqueados no Lab.
- As credenciais do Lab expiram em cerca de 4 horas e os recursos param quando a sessão acaba.

**Como escalar em produção:**
1. **Balanceador e várias EC2.** Um Application Load Balancer nas duas subnets públicas (que já existem para isso), com as EC2 num Auto Scaling Group em 2 AZs.
2. **Arquivos compartilhados.** O `moodledata` vai para o Amazon EFS, montado em todas as instâncias. As sessões vão para Redis (ElastiCache), porque o Moodle não pode guardar sessão em disco local com várias instâncias.
3. **Banco.** RDS `multi_az = true`, classe maior (`db.t3.medium` ou mais), autoscaling de armazenamento e réplicas de leitura para relatórios.
4. **HTTPS e domínio.** Certificado do ACM no ALB e domínio no Route 53. CloudFront para arquivos estáticos.
5. **Rede.** NAT Gateway (um por AZ) se as instâncias forem para subnets privadas atrás do ALB.

**Mudanças no Terraform:**
- No `compute`, trocar `aws_instance` por `aws_launch_template` + `aws_autoscaling_group`.
- Criar um módulo `loadbalancer` (`aws_lb`, `aws_lb_target_group`, `aws_lb_listener`) e um módulo `storage` (`aws_efs_file_system` + mount targets nas 2 AZs).
- No `database`, ligar `multi_az` e expor `instance_class` como variável.
- Mover o estado para backend S3 + DynamoDB (lock) quando mais de uma pessoa aplicar.

## Custo Estimado

Valores On-Demand públicos de `us-east-1`, para uso contínuo (730 horas/mês). No Learner Lab o custo sai do crédito educacional, e os recursos ficam ligados só durante a sessão: o gasto real é bem menor que o mensal abaixo.

| Serviço | Tipo/Configuração | Custo estimado (USD/mês) |
|---|---|---|
| EC2 | `t3.micro`, On-Demand, 730h (US$ 0,0104/h) | 7,59 |
| RDS PostgreSQL | `db.t3.micro` single-AZ, 730h (US$ 0,018/h) + 20 GB gp3 (US$ 0,115/GB) | 13,14 + 2,30 = 15,44 |
| Armazenamento EBS (EC2) | 20 GB gp3 (US$ 0,08/GB) | 1,60 |
| IPv4 público | 1 IP da EC2, 730h (US$ 0,005/h) | 3,65 |
| Transferência de dados | ~5 GB saída (dentro dos 100 GB/mês gratuitos) | 0,00 |
| VPC, subnets, IGW, route tables, security groups | Sem custo por hora (não há NAT Gateway) | 0,00 |
| **Total estimado** | | **≈ 28,28** |

O backup automático do RDS (1 dia) fica dentro da cota gratuita, igual ao tamanho do banco. Com a EC2 em `t3.medium` (referência do template), a linha da EC2 passaria a cerca de US$ 30,37 e o total a cerca de US$ 51.

> Referência: [AWS Pricing Calculator](https://calculator.aws/). Os preços unitários acima são os públicos de `us-east-1` e podem mudar; confira na calculadora no dia da entrega.
