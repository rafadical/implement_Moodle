# Implementation Plan: Verificação do Módulo Terraform `networking`

## Overview

O módulo `terraform/modules/networking` já está implementado. Este plano cobre apenas tarefas de **verificação** — formatação, validação de sintaxe, conferência do plano Terraform, inspeção das regras dos Security Groups, checagem dos outputs e auditoria de restrições do Learner Lab. Nenhuma tarefa altera o código existente.

## Task Dependency Graph

```json
{
  "waves": [
    {
      "wave": 1,
      "tasks": ["1"],
      "description": "Verificação de formatação"
    },
    {
      "wave": 2,
      "tasks": ["2"],
      "description": "Validação de sintaxe e referências"
    },
    {
      "wave": 3,
      "tasks": ["3"],
      "description": "Conferência do plano Terraform"
    },
    {
      "wave": 4,
      "tasks": ["4", "5", "6", "7"],
      "description": "Inspeção de Security Groups, outputs e restrições do Learner Lab"
    }
  ]
}
```

## Tasks

- [x] 1. Verificar formatação dos arquivos Terraform
  - Executar `terraform fmt -check -recursive` a partir de `terraform/` para confirmar que todos os `.tf` estão formatados segundo o padrão HashiCorp.
  - Se o comando retornar diferenças, executar `terraform fmt -recursive` para corrigir e confirmar com `git diff` que não há alterações funcionais.
  - **Requisitos:** 1, 2, 3, 4, 5, 6
  - **Arquivos:** `terraform/modules/networking/main.tf`, `terraform/modules/networking/variables.tf`, `terraform/modules/networking/outputs.tf`

- [x] 2. Validar sintaxe e referências internas do módulo
  - Executar `terraform init` (se `.terraform/` não existir) seguido de `terraform validate` a partir de `terraform/`.
  - Confirmar saída `Success! The configuration is valid.` sem warnings.
  - **Requisitos:** 1, 2, 3, 4, 5, 6, 7
  - **Arquivos:** `terraform/modules/networking/main.tf`, `terraform/modules/networking/variables.tf`, `terraform/modules/networking/outputs.tf`

- [ ] 3. Conferir recursos e valores planejados via `terraform plan`
  - Executar `terraform plan` a partir de `terraform/` com `terraform.tfvars` preenchido (ver `terraform.tfvars.example`).
  - Confirmar que o plano inclui exatamente estes recursos do módulo `networking`: `aws_vpc` (×1), `aws_internet_gateway` (×1), `aws_subnet` (×4), `aws_route_table` (×2), `aws_route_table_association` (×4), `aws_security_group` (×2).
  - Confirmar que os CIDRs planejados para `vpc_cidr = "10.0.0.0/16"` são `10.0.1.0/24` e `10.0.2.0/24` (públicas) e `10.0.11.0/24` e `10.0.12.0/24` (privadas).
  - Confirmar que `enable_dns_support` e `enable_dns_hostnames` aparecem como `true` no plano da VPC.
  - **Requisitos:** 1.1, 1.2, 1.3, 2.1, 2.2, 2.4, 2.5, 3.1, 3.2, 3.4
  - **Arquivos:** `terraform/modules/networking/main.tf`

- [ ] 4. Conferir regras do Security Group sg-app
  - No output de `terraform plan` (ou `terraform show -json` após apply), localizar o recurso `aws_security_group` com nome `*-sg-app`.
  - Verificar que há exatamente uma regra de ingress para a porta 80/TCP com `cidr_blocks = ["0.0.0.0/0"]`.
  - Verificar que há exatamente uma regra de ingress para a porta 22/TCP com `cidr_blocks` igual ao valor de `var.ssh_allowed_cidr` (deve ser CIDR restrito, não `0.0.0.0/0`).
  - Verificar que há exatamente uma regra de egress com `protocol = "-1"` e `cidr_blocks = ["0.0.0.0/0"]`.
  - Confirmar que não há outras regras de ingress.
  - **Requisitos:** 4.1, 4.2, 4.3, 4.4, 4.5, 8.3
  - **Arquivos:** `terraform/modules/networking/main.tf`

- [ ] 5. Conferir regras do Security Group sg-db
  - No output de `terraform plan` (ou `terraform show -json` após apply), localizar o recurso `aws_security_group` com nome `*-sg-db`.
  - Verificar que há exatamente uma regra de ingress para a porta 5432/TCP com `source_security_group_id` apontando para o sg-app e que `cidr_blocks` está vazio nessa regra.
  - Verificar que não há outras regras de ingress.
  - Verificar que não há regras de egress explícitas no recurso.
  - **Requisitos:** 5.1, 5.2, 5.3, 5.4, 5.5, 8.2
  - **Arquivos:** `terraform/modules/networking/main.tf`

- [ ] 6. Conferir outputs do módulo
  - No output de `terraform plan`, verificar que os cinco outputs estão presentes: `vpc_id`, `public_subnet_ids`, `private_subnet_ids`, `app_sg_id`, `db_sg_id`.
  - Verificar que `public_subnet_ids` e `private_subnet_ids` são listas (`list(string)`).
  - Confirmar em `terraform/main.tf` que `module.compute` referencia `module.networking.public_subnet_ids[0]` e `module.networking.app_sg_id`.
  - Confirmar em `terraform/main.tf` que `module.database` referencia `module.networking.private_subnet_ids` e `module.networking.db_sg_id`.
  - Opcional (pós-apply): executar `terraform output -json` e confirmar que nenhum valor é `null` e as listas têm comprimento 2.
  - **Requisitos:** 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 8.5
  - **Arquivos:** `terraform/modules/networking/outputs.tf`, `terraform/main.tf`

- [x] 7. Verificar ausência de recursos bloqueados pelo Learner Lab
  - Executar o comando abaixo a partir da raiz do repositório e confirmar que não há resultados:
    ```powershell
    Select-String -Path terraform/modules/networking/*.tf -Pattern "aws_iam|aws_route53|aws_acm|aws_cloudfront|aws_nat_gateway|aws_eip"
    ```
  - Confirmar que o módulo não contém nenhum dos tipos: `aws_iam_role`, `aws_iam_user`, `aws_iam_policy`, `aws_iam_instance_profile`, `aws_route53_zone`, `aws_route53_record`, `aws_acm_certificate`, `aws_cloudfront_distribution`, `aws_eip`, `aws_nat_gateway`.
  - **Requisitos:** 7.1, 7.2, 7.3, 7.4, 7.5
  - **Arquivos:** `terraform/modules/networking/main.tf`

## Notes

- As tarefas 4, 5, 6 e 7 podem ser executadas em paralelo após a conclusão da tarefa 3.
- Para as tarefas que exigem `terraform plan`, um `terraform.tfvars` válido é necessário. Use `terraform.tfvars.example` como referência e preencha `ssh_allowed_cidr` com seu IP público no formato `/32`.
- Nenhuma tarefa deste plano requer acesso a uma conta AWS ativa — `terraform validate` e a inspeção de arquivos `.tf` funcionam offline. `terraform plan` requer credenciais AWS válidas.
