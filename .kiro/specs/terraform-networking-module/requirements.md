# Documento de Requisitos — Módulo Terraform `networking`

## Introdução

O módulo `terraform/modules/networking` provisiona toda a infraestrutura de rede necessária para hospedar o Moodle 4.1 na AWS (região `us-east-1`, AWS Academy Learner Lab). O módulo cria uma VPC isolada com sub-redes públicas e privadas em duas Zonas de Disponibilidade, o Internet Gateway, as tabelas de rotas correspondentes e dois Security Groups — um para a camada de aplicação (EC2) e outro para a camada de banco de dados (RDS). Os outputs exportados são consumidos pelos módulos `database` e `compute`.

O módulo **não** cria nem referencia recursos IAM, Route 53, ACM ou CloudFront, respeitando as restrições do Learner Lab.

---

## Glossário

| Termo | Definição |
|---|---|
| **VPC** | Virtual Private Cloud — rede virtual isolada na AWS dentro da qual todos os recursos são provisionados. |
| **CIDR** | Classless Inter-Domain Routing — notação para definir intervalos de endereços IP (ex.: `10.0.0.0/16`). |
| **Sub-rede pública** | Sub-rede associada a uma tabela de rotas que contém uma rota `0.0.0.0/0` apontando para o Internet Gateway; instâncias ganham IP público automático. |
| **Sub-rede privada** | Sub-rede cuja tabela de rotas contém apenas a rota local da VPC; sem acesso direto à internet. |
| **IGW** | Internet Gateway — componente que conecta a VPC à internet pública. |
| **Tabela de rotas** | Conjunto de regras que determinam para onde o tráfego de rede de uma sub-rede é encaminhado. |
| **Security Group** | Firewall virtual com estado (stateful) aplicado a nível de recurso AWS; define regras de ingress (entrada) e egress (saída). |
| **sg-app** | Security Group da instância EC2 que executa o Moodle. |
| **sg-db** | Security Group da instância RDS PostgreSQL. |
| **Ingress** | Tráfego de rede de entrada em um recurso. |
| **Egress** | Tráfego de rede de saída de um recurso. |
| **AZ** | Availability Zone — data center fisicamente separado dentro de uma região AWS. |
| **cidrsubnet** | Função do Terraform que calcula sub-redes a partir de um bloco CIDR pai, dado um incremento de bits e um índice. |
| **map_public_ip_on_launch** | Atributo de sub-rede que, quando `true`, atribui automaticamente um endereço IPv4 público a toda instância lançada na sub-rede. |
| **IMDSv2** | Instance Metadata Service v2 — versão mais segura do serviço de metadados da EC2, exigida pelo módulo `compute`. |
| **Módulo** | Conjunto de arquivos Terraform reutilizável que encapsula recursos relacionados. |
| **Output** | Valor exportado por um módulo Terraform para ser consumido por outros módulos ou pela raiz. |
| **Learner Lab** | Ambiente AWS Academy com restrições de serviço (sem IAM customizado, Route 53, ACM, CloudFront). |

---

## Requisitos

### Requisito 1 — VPC com suporte a DNS

**User Story:** Como operador de infraestrutura, quero uma VPC com DNS habilitado, para que a EC2 receba um hostname DNS público e o endpoint do RDS seja resolvido dentro da rede.

#### Critérios de Aceitação

1. THE Módulo_Networking SHALL criar uma VPC com bloco CIDR igual ao valor de `var.vpc_cidr` (valor esperado `10.0.0.0/16`).
2. THE Módulo_Networking SHALL habilitar `enable_dns_support = true` na VPC.
3. THE Módulo_Networking SHALL habilitar `enable_dns_hostnames = true` na VPC.
4. THE Módulo_Networking SHALL nomear a VPC como `${var.project_name}-vpc` via tag `Name`.
5. THE Módulo_Networking SHALL criar o recurso na região `us-east-1` conforme configurado no provider raiz.

---

### Requisito 2 — Sub-redes em duas Zonas de Disponibilidade

**User Story:** Como operador de infraestrutura, quero sub-redes públicas e privadas em duas AZs distintas, para que a topologia de rede suporte o DB Subnet Group (que exige no mínimo duas AZs) e permita expansão futura.

#### Critérios de Aceitação

1. THE Módulo_Networking SHALL criar 2 sub-redes públicas, cada uma em uma AZ diferente (as duas primeiras AZs disponíveis retornadas por `data.aws_availability_zones`).
2. THE Módulo_Networking SHALL calcular os blocos CIDR das sub-redes públicas como `cidrsubnet(var.vpc_cidr, 8, 1)` e `cidrsubnet(var.vpc_cidr, 8, 2)` (resultando em `10.0.1.0/24` e `10.0.2.0/24` para `vpc_cidr = 10.0.0.0/16`).
3. THE Módulo_Networking SHALL definir `map_public_ip_on_launch = true` nas sub-redes públicas.
4. THE Módulo_Networking SHALL criar 2 sub-redes privadas, cada uma em uma AZ diferente (as mesmas duas AZs usadas pelas sub-redes públicas).
5. THE Módulo_Networking SHALL calcular os blocos CIDR das sub-redes privadas como `cidrsubnet(var.vpc_cidr, 8, 11)` e `cidrsubnet(var.vpc_cidr, 8, 12)` (resultando em `10.0.11.0/24` e `10.0.12.0/24` para `vpc_cidr = 10.0.0.0/16`).
6. THE Módulo_Networking SHALL definir `map_public_ip_on_launch` como `false` (padrão) nas sub-redes privadas.
7. THE Módulo_Networking SHALL nomear cada sub-rede como `${var.project_name}-publica-<az>` ou `${var.project_name}-privada-<az>` via tag `Name`, onde `<az>` é o nome da AZ correspondente.

---

### Requisito 3 — Internet Gateway e tabelas de rotas

**User Story:** Como operador de infraestrutura, quero um Internet Gateway com roteamento correto, para que instâncias nas sub-redes públicas alcancem a internet e as sub-redes privadas permaneçam isoladas.

#### Critérios de Aceitação

1. THE Módulo_Networking SHALL criar um Internet Gateway associado à VPC e nomeá-lo `${var.project_name}-igw`.
2. THE Módulo_Networking SHALL criar uma tabela de rotas pública com uma rota `0.0.0.0/0` apontando para o Internet Gateway.
3. THE Módulo_Networking SHALL associar a tabela de rotas pública às 2 sub-redes públicas.
4. THE Módulo_Networking SHALL criar uma tabela de rotas privada contendo apenas a rota local da VPC (nenhuma rota para a internet).
5. THE Módulo_Networking SHALL associar a tabela de rotas privada às 2 sub-redes privadas.
6. THE Módulo_Networking SHALL nomear as tabelas de rotas como `${var.project_name}-rt-publica` e `${var.project_name}-rt-privada` via tag `Name`.
7. THE Módulo_Networking SHALL não criar um NAT Gateway.

---

### Requisito 4 — Security Group da camada de aplicação (sg-app)

**User Story:** Como operador de infraestrutura, quero um Security Group para a EC2 que permita tráfego HTTP público e SSH restrito, para que o Moodle seja acessível na porta 80 e o acesso administrativo via SSH fique limitado a um único CIDR.

#### Critérios de Aceitação

1. THE Módulo_Networking SHALL criar o Security Group `sg-app` com o nome `${var.project_name}-sg-app`, associado à VPC.
2. THE Módulo_Networking SHALL adicionar uma regra de ingress na porta 80/TCP com origem `0.0.0.0/0` ao `sg-app`.
3. THE Módulo_Networking SHALL adicionar uma regra de ingress na porta 22/TCP com origem `var.ssh_allowed_cidr` ao `sg-app`.
4. THE Módulo_Networking SHALL adicionar uma regra de egress liberando todo o tráfego de saída (`0.0.0.0/0`, todos os protocolos) ao `sg-app`.
5. THE Módulo_Networking SHALL nomear o `sg-app` com a tag `Name = "sg-app"`.
6. WHERE `var.ssh_allowed_cidr` for um bloco `/32`, THE Módulo_Networking SHALL restringir o acesso SSH a um único endereço IP.

---

### Requisito 5 — Security Group da camada de banco de dados (sg-db)

**User Story:** Como operador de infraestrutura, quero um Security Group para o RDS que aceite conexões PostgreSQL somente da EC2, para que o banco de dados não seja acessível por nenhuma outra origem dentro ou fora da VPC.

#### Critérios de Aceitação

1. THE Módulo_Networking SHALL criar o Security Group `sg-db` com o nome `${var.project_name}-sg-db`, associado à VPC.
2. THE Módulo_Networking SHALL adicionar uma regra de ingress na porta 5432/TCP com origem referenciada pelo ID do `sg-app` (referência por Security Group, não por bloco CIDR).
3. THE Módulo_Networking SHALL não adicionar nenhuma outra regra de ingress ao `sg-db`.
4. THE Módulo_Networking SHALL não adicionar nenhuma regra de egress explícita ao `sg-db`.
5. THE Módulo_Networking SHALL nomear o `sg-db` com a tag `Name = "sg-db"`.

---

### Requisito 6 — Outputs para módulos dependentes

**User Story:** Como desenvolvedor de infraestrutura, quero que o módulo exporte os identificadores dos recursos criados, para que os módulos `database` e `compute` possam referenciar a rede sem duplicar lógica.

#### Critérios de Aceitação

1. THE Módulo_Networking SHALL exportar o output `vpc_id` com o ID da VPC criada.
2. THE Módulo_Networking SHALL exportar o output `public_subnet_ids` como uma lista com os IDs das 2 sub-redes públicas.
3. THE Módulo_Networking SHALL exportar o output `private_subnet_ids` como uma lista com os IDs das 2 sub-redes privadas.
4. THE Módulo_Networking SHALL exportar o output `app_sg_id` com o ID do Security Group `sg-app`.
5. THE Módulo_Networking SHALL exportar o output `db_sg_id` com o ID do Security Group `sg-db`.
6. WHEN o `terraform apply` for concluído com sucesso, THE Módulo_Networking SHALL garantir que todos os cinco outputs sejam não-nulos.

---

### Requisito 7 — Restrições do AWS Academy Learner Lab

**User Story:** Como operador no AWS Academy Learner Lab, quero que o módulo respeite as restrições do ambiente, para que o `terraform apply` não falhe por tentar criar recursos bloqueados pela política do Lab.

#### Critérios de Aceitação

1. THE Módulo_Networking SHALL não criar recursos do tipo `aws_iam_role`, `aws_iam_user`, `aws_iam_policy` nem `aws_iam_instance_profile`.
2. THE Módulo_Networking SHALL não criar recursos do tipo `aws_route53_zone`, `aws_route53_record` nem outros recursos do Route 53.
3. THE Módulo_Networking SHALL não criar recursos do tipo `aws_acm_certificate` nem outros recursos do ACM.
4. THE Módulo_Networking SHALL não criar recursos do tipo `aws_cloudfront_distribution` nem outros recursos do CloudFront.
5. THE Módulo_Networking SHALL não criar um `aws_eip` nem um `aws_nat_gateway`.

---

### Requisito 8 — Propriedades de corretude (Property-Based Testing)

**User Story:** Como engenheiro de qualidade, quero propriedades verificáveis do módulo, para que testes automatizados detectem regressões sem depender de valores fixos.

#### Critérios de Aceitação

1. FOR ALL valores válidos de `vpc_cidr` com prefixo `/16`, THE Módulo_Networking SHALL calcular o primeiro CIDR de sub-rede pública como `cidrsubnet(vpc_cidr, 8, 1)` e o primeiro CIDR de sub-rede privada como `cidrsubnet(vpc_cidr, 8, 11)`.
2. THE Módulo_Networking SHALL garantir que nenhuma regra de ingress do `sg-db` contenha `cidr_blocks` preenchido; a origem deve ser sempre um Security Group (referência por ID).
3. THE Módulo_Networking SHALL garantir que nenhuma regra de ingress do `sg-app` para a porta 22 tenha `cidr_blocks = ["0.0.0.0/0"]`; a variável `ssh_allowed_cidr` deve ser sempre um CIDR restrito.
4. THE Módulo_Networking SHALL garantir que todas as sub-redes públicas tenham `map_public_ip_on_launch = true` e todas as sub-redes privadas tenham `map_public_ip_on_launch = false`.
5. FOR ALL execuções de `terraform apply` bem-sucedidas, THE Módulo_Networking SHALL produzir os cinco outputs (`vpc_id`, `public_subnet_ids`, `private_subnet_ids`, `app_sg_id`, `db_sg_id`) com valores não-nulos e não-vazios.
