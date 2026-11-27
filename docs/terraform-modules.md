# Módulos Terraform

## Raízes e limites

`terraform/` mantém o state local existente e declara apenas o bucket `devops-lab-relatorios` e seu versionamento. `terraform/services/` usa state local independente e declara a role, a fila e a tabela. Isso permite revisar a migração sem misturar criações. Execute cada comando na raiz indicada e mantenha os dois states e os planos fora do Git. As raízes configuram explicitamente S3, IAM, SQS, DynamoDB, EC2 e STS em `http://127.0.0.1:4566`. EC2 e STS não são provisionados nesta fase; o identificador de serviço na trust policy IAM só descreve uma relação de confiança.

Cada módulo filho declara o provider esperado e herda a configuração da raiz. Isso permite reutilizar a estrutura sem embutir credenciais ou endpoints no módulo. Antes de introduzir outro serviço AWS, declare o endpoint local e valide sua API.

| Módulo | Recurso | Entradas | Outputs e limites |
| --- | --- | --- | --- |
| `s3` | Bucket e versionamento | `bucket_name`, `versioning_status` (`Enabled` por padrão, ou `Suspended`), `tags` | `bucket_name`, `bucket_arn`, `versioning_status`. O bucket preservado usa as três tags existentes. |
| `iam` | Role | `name`, `assume_role_policy` em JSON, `tags` | `name`, `arn`. A role declara confiança. Políticas de permissão e testes de `AssumeRole` estão fora do escopo desta configuração. |
| `sqs` | Fila Standard | `name`, `visibility_timeout_seconds` (30), `message_retention_seconds` (345600), `tags` | `url`, `arn`. A URL é retornada pelo emulador. Verifique seu host a partir do contexto do cliente. |
| `dynamodb` | Tabela on-demand | `name`, `partition_key`, `partition_key_type` (`S` por padrão, ou `N` ou `B`), `tags` | `name`, `arn`. Chave de partição simples, sem índices ou chave de ordenação. |

Tags opcionais usam mapa vazio por padrão. As instâncias do laboratório usam `Name`, `Environment=dev` e `ManagedBy=Terraform`. A raiz de serviços expõe ARN da role, URL da fila e nome da tabela. Os outputs do módulo S3 estão disponíveis para referências dentro da raiz, como `module.relatorios.bucket_arn`. Expor novos outputs na raiz S3 adicionaria mudanças ao plano inicial de migração.

## Migração e validações

Um módulo agrupa recursos e define uma interface. As `variables` recebem parâmetros do chamador, e os `outputs` expõem valores úteis a outros módulos ou ferramentas. Um bloco `moved` informa a correspondência entre um endereço antigo e um novo no state. O Terraform usa essa correspondência no planejamento. A aplicação autorizada é que registra os novos endereços.

- `aws_s3_bucket.relatorios` → `module.relatorios.aws_s3_bucket.this`
- `aws_s3_bucket_versioning.relatorios` → `module.relatorios.aws_s3_bucket_versioning.this`

O aceite exige os dois movimentos, zero ações de criação, alteração e destruição e ausência de alterações nos outputs da raiz S3. O refresh pode mostrar um estado calculado observado anteriormente no campo agregado de versionamento do bucket. Confira o estado vivo com a AWS CLI e inspecione as ações no JSON. Preserve os blocos `moved` enquanto houver states com os endereços antigos.

Os alvos `make fmt-check`, `make validate` e `make smoke-s3` executam verificações locais. `make plan-migration` e `make plan-services` usam, respectivamente, `terraform/` e `terraform/services/`. O código 2 de `-detailed-exitcode` pode ocorrer em plano com movimentos e zero mutações de recursos. Para salvar e comparar planos em diretório protegido, use o exemplo abaixo no WSL. Repita com outro nome para cada revisão.

```bash
umask 077
dir=$(mktemp -d "$HOME/devops-lab-plans.XXXXXXXX")
tf_local() {
  env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/nonexistent CHECKPOINT_DISABLE=1 \
    AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_EC2_METADATA_DISABLED=true \
    AWS_ENDPOINT_URL=http://127.0.0.1:4566 NO_PROXY=127.0.0.1 terraform "$@"
}
tf_local -chdir=terraform plan -input=false -out="$dir/migration.tfplan"
tf_local -chdir=terraform/services plan -input=false -out="$dir/services.tfplan"
chmod 600 "$dir/"*.tfplan
sha256sum "$dir/"*.tfplan
```

O ensaio de API em instância isolada valida operações específicas da versão 1.5.44 do MiniStack. Um plano verifica configuração e ações pretendidas. As chamadas reais do provider ao criar recursos na raiz de serviços exigem teste após aprovação do plano. As evidências e lacunas constam em [TEST_RESULTS.md](TEST_RESULTS.md).

**Desafio:** explique por que um `moved` é suficiente para um recurso já registrado com outro endereço e por que um recurso existente fora do state exigiria uma decisão de importação.

## Reprodução do teste de compatibilidade

`make test-compat` inicia a imagem por digest em `127.0.0.1:14569` e usa dados sintéticos. A porta deve estar livre. O script para a instância de teste ao terminar, preserva o contêiner e registra o log em diretório privado. Ele valida os serviços pela AWS CLI com credenciais fictícias. VPC, EC2, operações de exclusão e aplicação de planos ficam fora do ensaio.
