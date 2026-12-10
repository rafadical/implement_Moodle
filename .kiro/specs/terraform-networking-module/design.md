# Design Técnico — Módulo Terraform `networking`

## Overview

O módulo `terraform/modules/networking` provisiona toda a camada de rede da solução Moodle na AWS (região `us-east-1`, AWS Academy Learner Lab). Ele cria uma VPC dedicada com sub-redes públicas e privadas em duas Zonas de Disponibilidade, o Internet Gateway, as tabelas de rotas e dois Security Groups — `sg-app` para a EC2 e `sg-db` para o RDS. Os outputs são consumidos pelos módulos `database` e `compute`.

O módulo não gerencia computação, banco de dados, IAM, DNS externo, certificados nem CDN. Essas responsabilidades pertencem aos outros módulos ou estão explicitamente fora do escopo do Learner Lab.

---

## Architecture

```
Internet
   │  HTTP :80
   ▼
Internet Gateway (aws_internet_gateway.this)
   │
   ▼
Route Table pública — 0.0.0.0/0 → IGW
   ├── Subnet pública us-east-1a  10.0.1.0/24   (aws_subnet.publica[0])
   └── Subnet pública us-east-1b  10.0.2.0/24   (aws_subnet.publica[1])
            │
            │  EC2 (módulo compute) — sg-app
            │  PostgreSQL :5432
            ▼
Route Table privada — somente rota local
   ├── Subnet privada us-east-1a  10.0.11.0/24  (aws_subnet.privada[0])
   └── Subnet privada us-east-1b  10.0.12.0/24  (aws_subnet.privada[1])
            │
            └── RDS (módulo database) — sg-db
```

A VPC usa o bloco `10.0.0.0/16`. Os CIDRs das sub-redes são calculados por `cidrsubnet(var.vpc_cidr, 8, n)`, o que permite trocar o CIDR raiz sem alterar nenhuma outra linha de código.

**Dependências entre módulos:**

```
module.networking
    ├── public_subnet_ids[0]  ──►  module.compute.subnet_id
    ├── app_sg_id             ──►  module.compute.app_sg_id
    ├── private_subnet_ids    ──►  module.database.private_subnet_ids
    └── db_sg_id              ──►  module.database.db_sg_id
```

O Terraform resolve a ordem de criação pelas referências: `networking` é criado antes de `database` e `compute`. Não há `depends_on` explícito no código raiz.

---

## Components and Interfaces

### Variáveis de entrada

| Nome | Tipo | Descrição |
|---|---|---|
| `project_name` | `string` | Prefixo aplicado ao nome de todos os recursos do módulo. |
| `vpc_cidr` | `string` | Bloco CIDR da VPC; valor de referência `10.0.0.0/16`. Os CIDRs das sub-redes são derivados deste valor via `cidrsubnet`. |
| `ssh_allowed_cidr` | `string` | CIDR autorizado para a regra de ingress SSH (porta 22) no sg-app. Recomenda-se `/32`. |

### Outputs

| Nome | Tipo | Valor | Consumido por |
|---|---|---|---|
| `vpc_id` | `string` | `aws_vpc.this.id` | Disponível na raiz; não consumido diretamente pelos outros módulos. |
| `public_subnet_ids` | `list(string)` | `aws_subnet.publica[*].id` | `module.compute` → `subnet_id = module.networking.public_subnet_ids[0]` |
| `private_subnet_ids` | `list(string)` | `aws_subnet.privada[*].id` | `module.database` → `private_subnet_ids = module.networking.private_subnet_ids` |
| `app_sg_id` | `string` | `aws_security_group.app.id` | `module.compute` → `app_sg_id = module.networking.app_sg_id` |
| `db_sg_id` | `string` | `aws_security_group.db.id` | `module.database` → `db_sg_id = module.networking.db_sg_id` |

### Recursos Terraform

#### `data.aws_availability_zones.disponiveis`

Consulta as AZs disponíveis na região do provider. O local `azs` seleciona as duas primeiras via `slice(..., 0, 2)`, resultando em `us-east-1a` e `us-east-1b` no Learner Lab.

#### `aws_vpc.this`

| Atributo | Valor |
|---|---|
| `cidr_block` | `var.vpc_cidr` (`10.0.0.0/16`) |
| `enable_dns_support` | `true` |
| `enable_dns_hostnames` | `true` — necessário para hostname público na EC2 e resolução do endpoint do RDS dentro da VPC |
| Tag `Name` | `${var.project_name}-vpc` |

#### `aws_internet_gateway.this`

Associado à VPC via `vpc_id = aws_vpc.this.id`. Tag `Name`: `${var.project_name}-igw`.

#### Sub-redes (`aws_subnet`)

Ambos os recursos usam `count = 2`, iterando sobre `local.azs`.

| Recurso | CIDR (para `vpc_cidr = 10.0.0.0/16`) | AZ | `map_public_ip_on_launch` |
|---|---|---|---|
| `aws_subnet.publica[0]` | `10.0.1.0/24` — `cidrsubnet(vpc_cidr, 8, 1)` | `us-east-1a` | `true` |
| `aws_subnet.publica[1]` | `10.0.2.0/24` — `cidrsubnet(vpc_cidr, 8, 2)` | `us-east-1b` | `true` |
| `aws_subnet.privada[0]` | `10.0.11.0/24` — `cidrsubnet(vpc_cidr, 8, 11)` | `us-east-1a` | `false` (padrão) |
| `aws_subnet.privada[1]` | `10.0.12.0/24` — `cidrsubnet(vpc_cidr, 8, 12)` | `us-east-1b` | `false` (padrão) |

#### Tabelas de Rotas

**Route table pública** (`aws_route_table.publica`): rota `0.0.0.0/0 → IGW`. Associada às duas sub-redes públicas via `aws_route_table_association.publica` (count = 2).

**Route table privada** (`aws_route_table.privada`): sem nenhuma rota explícita além da rota local automática da VPC. Associada às duas sub-redes privadas via `aws_route_table_association.privada` (count = 2). Não há NAT Gateway.

#### Security Group `aws_security_group.app` (sg-app)

Nome: `${var.project_name}-sg-app`. A AWS rejeita nomes que começam com `sg-`; a tag `Name = "sg-app"` mantém o rótulo legível.

| Direção | Protocolo | Porta | Origem/Destino | Propósito |
|---|---|---|---|---|
| Ingress | TCP | 80 | `0.0.0.0/0` | Acesso público ao Moodle via HTTP |
| Ingress | TCP | 22 | `var.ssh_allowed_cidr` | SSH restrito ao IP/CIDR do operador |
| Egress | todos | 0–65535 | `0.0.0.0/0` | Pacotes dnf, imagens Docker, git clone, conexão ao RDS |

#### Security Group `aws_security_group.db` (sg-db)

Nome: `${var.project_name}-sg-db`. Tag `Name = "sg-db"`.

| Direção | Protocolo | Porta | Origem | Propósito |
|---|---|---|---|---|
| Ingress | TCP | 5432 | `aws_security_group.app.id` (referência por SG, não por CIDR) | Apenas a EC2 do Moodle acessa o PostgreSQL |

Nenhuma regra de egress explícita.

---

## Data Models

O módulo não define nem persiste modelos de dados de aplicação. As estruturas de dados relevantes são os tipos de outputs exportados:

| Output | Tipo Terraform | Exemplo de valor após apply |
|---|---|---|
| `vpc_id` | `string` | `"vpc-0a1b2c3d4e5f"` |
| `public_subnet_ids` | `list(string)` | `["subnet-aaaa", "subnet-bbbb"]` |
| `private_subnet_ids` | `list(string)` | `["subnet-cccc", "subnet-dddd"]` |
| `app_sg_id` | `string` | `"sg-0123456789abcdef0"` |
| `db_sg_id` | `string` | `"sg-0fedcba9876543210"` |

Todos os IDs são strings opacas geradas pela AWS após o `terraform apply`. As listas `public_subnet_ids` e `private_subnet_ids` têm sempre comprimento 2, na mesma ordem de índice das AZs selecionadas.

---

## Correctness Properties

### Property 1: Cálculo de CIDRs por `cidrsubnet`

Para qualquer `vpc_cidr` com prefixo `/16` válido, `cidrsubnet(vpc_cidr, 8, 1)` deve ser o CIDR da primeira sub-rede pública e `cidrsubnet(vpc_cidr, 8, 11)` deve ser o CIDR da primeira sub-rede privada.

**Validates: Requirements 2.2, 2.5**

**Como verificar:** `terraform plan -var vpc_cidr=X.X.0.0/16` com diferentes valores de X e inspecionar os CIDRs planejados nas sub-redes.

### Property 2: sg-db sem `cidr_blocks`

Nenhuma regra de ingress do `sg-db` deve conter `cidr_blocks` preenchido; a origem deve ser sempre um Security Group (referência por ID).

**Validates: Requirements 5.2, 5.3, 8.2**

**Como verificar:** `terraform show -json` após apply — verificar que `aws_security_group.db.ingress[*].cidr_blocks` é vazio em todas as regras.

### Property 3: SSH no `sg-app` não exposto globalmente

Nenhuma regra de ingress do `sg-app` para a porta 22 deve usar `cidr_blocks = ["0.0.0.0/0"]`. A variável `ssh_allowed_cidr` deve sempre receber um CIDR restrito antes do apply.

**Validates: Requirements 4.3, 8.3**

**Como verificar:** `terraform plan -var ssh_allowed_cidr=0.0.0.0/0` deve falhar com a mensagem da validação da variável.

### Property 4: `map_public_ip_on_launch` correto por tipo de sub-rede

Todas as sub-redes públicas devem ter `map_public_ip_on_launch = true`. Todas as sub-redes privadas devem ter `map_public_ip_on_launch = false`.

**Validates: Requirements 2.3, 2.6, 8.4**

**Como verificar:** `terraform show -json` após apply — verificar o atributo `map_public_ip_on_launch` em cada `aws_subnet`.

### Property 5: Outputs não-nulos após apply

Após `terraform apply` bem-sucedido, os cinco outputs (`vpc_id`, `public_subnet_ids`, `private_subnet_ids`, `app_sg_id`, `db_sg_id`) devem ser não-nulos e não-vazios.

**Validates: Requirements 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 8.5**

**Como verificar:** `terraform output -json` — confirmar que nenhum valor é `null` e nenhuma lista está vazia.

---

## Error Handling

| Situação | Comportamento |
|---|---|
| `var.vpc_cidr` inválido (formato incorreto) | O provider AWS rejeita o bloco CIDR durante o plan e retorna erro antes de criar qualquer recurso. |
| Menos de 2 AZs disponíveis na região | `slice(..., 0, 2)` lança erro de índice fora do intervalo durante o plan, impedindo o apply. |
| `var.ssh_allowed_cidr = "0.0.0.0/0"` ou CIDR inválido | O bloco `validation` da variável (no módulo e na raiz) rejeita o valor no `plan`, antes de criar qualquer recurso. |
| `var.project_name` vazio | A AWS aceita tags com valor vazio; os recursos são criados com nome `-vpc`, `-igw`, etc. Recomenda-se validação na camada raiz. |

---

## Testing Strategy

A verificação do módulo é feita sem apply real, usando apenas inspeção estática e do plano:

1. **`terraform fmt -check -recursive`** — garante formatação consistente em todos os `.tf`.
2. **`terraform validate`** — verifica sintaxe e referências internas sem acessar a AWS.
3. **`terraform plan`** — confirma os recursos planejados e os valores calculados (CIDRs, nomes de tags).
4. **Inspeção manual das regras dos Security Groups** — conferir ingress/egress do `sg-app` e `sg-db` contra os critérios do Requisito 4 e Requisito 5.
5. **`terraform output -json`** (pós-apply) — verificar que os cinco outputs são não-nulos.

Nenhum apply em conta real é exigido para a fase de validação estática.

---

## Decisões de Design

| Decisão | Justificativa |
|---|---|
| CIDRs calculados por `cidrsubnet` | Trocar `var.vpc_cidr` recalcula todos os /24 automaticamente, sem editar sub-redes individualmente. |
| AZs via data source | Evita IDs de AZ fixos no código; funciona em qualquer região sem alteração. |
| `count = 2` em vez de `for_each` | As sub-redes são homogêneas e indexadas; `count` é mais simples aqui do que um `for_each` com mapa. |
| Tabela de rotas privada explícita | Deixa claro no plano do Terraform que as sub-redes privadas não têm rota para a internet, sem depender da tabela padrão implícita da VPC. |
| sg-db referencia sg-app por ID | Garante menor privilégio: mesmo outra máquina dentro da VPC não alcança a porta 5432 se não for membro do sg-app. |
| Sem NAT Gateway | O Learner Lab tem crédito limitado e nenhum recurso nas sub-redes privadas precisa de saída para a internet. Um TODO no código documenta a evolução. |
| Nome do SG prefixado com `project_name` | A AWS reserva o prefixo `sg-`; o nome real começa com o nome do projeto e a tag `Name` mantém os rótulos legíveis `sg-app` / `sg-db`. |
