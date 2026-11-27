# Runbook de recuperação do MiniStack

## Preparação

Execute no Bash do WSL a partir de `~/devops-lab`. Suspenda gravações de clientes durante o corte. Confirme com o responsável se há backups externos ou arquivos originais. Se localizar dados importantes, preserve a origem e suspenda a recriação. Valide a restauração em instância isolada, comparando inventário, versões e hashes antes de propor o corte.

```bash
docker ps -a --filter name=ministack
docker inspect --format '{{.Id}} {{.State.Status}} {{.Mounts}}' ministack
docker volume ls
docker logs --tail 80 ministack
umask 077
work=$(mktemp -d "$HOME/devops-lab-ministack-recovery.XXXXXXXX")
cp terraform/terraform.tfstate "$work/terraform.tfstate"
cmp terraform/terraform.tfstate "$work/terraform.tfstate"
```

Preserve o contêiner original por ID e registre seus mounts, projeto Compose e política de restart. Preserve também o Compose anterior. Para INC-001, a cópia original está no diretório privado `~/devops-lab-INC-001-cutover.UgTJZgpr`.

## Candidata e teste de persistência

Use a imagem fixada no [Compose ativo](../../ministack/docker-compose.yml). Configure `PERSIST_STATE=1`, `LOCALSTACK_PERSISTENCE=1`, `S3_PERSIST=1` e monte volumes separados em `STATE_DIR=/var/lib/ministack/state` e `S3_DATA_DIR=/var/lib/ministack/s3`. Na recuperação de 26/11, foram provisionados `devops-lab-ministack-state` e `devops-lab-ministack-s3` com `docker volume create`; o Compose passa a tratá-los como externos. Em outro ensaio, use volumes dedicados. Mantenha apenas um escritor por par de volumes.

```bash
s3_local() {
  local port=$1
  shift
  env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/nonexistent \
    AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test \
    AWS_EC2_METADATA_DISABLED=true AWS_MAX_ATTEMPTS=1 NO_PROXY=127.0.0.1 \
    aws --no-cli-pager --cli-connect-timeout 2 --cli-read-timeout 5 \
    --region us-east-1 --endpoint-url "http://127.0.0.1:$port" s3api "$@"
}
```

Inicie a candidata com `docker run --pull=never` e `-p 127.0.0.1:14566:4566`, timeout de parada de 30 segundos e os mounts acima. Espere o health check e a resposta de `s3_local 14566 list-buckets`. No ensaio, os comandos abaixo usaram arquivos sintéticos e a mesma chave para produzir versões distintas.

```bash
bucket=inc001-cutover-probe
printf 'INC-001 controlled cutover version 1\n' >"$work/v1"
printf 'INC-001 controlled cutover version 2\n' >"$work/v2"
s3_local 14566 create-bucket --bucket "$bucket"
s3_local 14566 put-bucket-versioning --bucket "$bucket" --versioning-configuration Status=Enabled
for v in 1 2; do
  s3_local 14566 put-object --bucket "$bucket" --key evidence.txt \
    --body "$work/v$v" --query VersionId --output text >"$work/id$v"
done
```

Em cada fase, confira `head-bucket`, `get-bucket-versioning` com resultado `Enabled`, e `list-object-versions` com os dois IDs. Baixe cada versão com `get-object --version-id` e o objeto mais recente sem ID. Rode `sha256sum` e `cmp` contra os originais. Repita após `docker restart -t 30 ministack-inc001-candidate` e, após o corte, use a porta `4566`. Falha em qualquer comparação interrompe o corte ou aciona rollback.

## Corte e validação

Na execução do INC-001, a candidata foi parada com `docker stop -t 30`. O original foi parado pelo ID e renomeado para `ministack-inc001-original`. Foi criado um novo contêiner com `docker compose up -d --pull never --no-build`, sob o projeto `devops-lab-ministack-recovery`, na porta 4566 e com os mesmos volumes da candidata. O arquivo ativo foi atualizado após o health check e a validação dos dados de teste. O projeto Compose distinto preserva o original, que pertence ao projeto `ministack`.

```bash
docker compose -f ministack/docker-compose.yml config --quiet
docker compose -f ministack/docker-compose.yml ps
docker inspect --format '{{.State.Health.Status}}' ministack
s3_local 4566 list-buckets --query 'Buckets[].Name'
```

Após validar a API e a integridade, gere um plano novo no diretório privado. Com `-detailed-exitcode`, código 2 indica mudanças e código 1 indica erro. Revise o plano exato com `terraform -chdir=terraform show -no-color "$plan"`. No INC-001, a inspeção JSON confirmou apenas duas ações `create`. Exija aprovação do Tech Lead para qualquer aplicação. Gere outro plano se a infraestrutura, o state ou a configuração mudar.

```bash
umask 077
plan="$work/post-cutover.tfplan"
env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/nonexistent \
  CHECKPOINT_DISABLE=1 TF_IN_AUTOMATION=1 AWS_ACCESS_KEY_ID=test \
  AWS_SECRET_ACCESS_KEY=test AWS_EC2_METADATA_DISABLED=true \
  AWS_ENDPOINT_URL=http://127.0.0.1:4566 NO_PROXY=127.0.0.1 \
  terraform -chdir=terraform plan -input=false -no-color -detailed-exitcode -out="$plan"
chmod 600 "$plan"
cmp terraform/terraform.tfstate "$work/terraform.tfstate"
```

## Rollback aprovado

Acione se o novo contêiner falhar em saúde, conectividade ou integridade e preserve os volumes novos. Pause clientes antes da troca. Confira IDs e nomes com `docker ps -a`. Durante o rollback, execute por ID para evitar iniciar o contêiner errado.

```bash
docker stop -t 30 60ded44dba83
docker rename 60ded44dba83 ministack-inc001-recovery-paused
docker rename 8b4897c56ebf ministack
docker start 8b4897c56ebf
docker inspect --format '{{.State.Health.Status}}' 8b4897c56ebf
s3_local 4566 list-buckets
```

Aguarde `healthy` e verifique a API após reiniciar o original. A baseline anterior do original era uma listagem vazia. Voltar ao original não restaura os buckets ausentes nem transfere os dados escritos nos volumes novos. Mantenha os dois projetos Compose fora de automações que tentem religá-los na mesma porta. Revise o Compose e gere um plano novo antes de retomar a recuperação. Rollback não foi acionado neste corte.

## Critério de encerramento

Confirmar a decisão do Tech Lead sobre perdas históricas, concluir a recuperação do bucket gerenciado e de seu versionamento, validar os objetos recuperáveis e obter plano sem alterações após reinício controlado. A situação de `lab-bucket` exige decisão própria. Validar também backup e restauração do par de volumes. Manter INC-001 aberto até aceite.

## Aplicação do plano e validação pós-recuperação

Antes de aplicar, confira o SHA-256 do plano aprovado, compare o state com o backup e valide o ID, a saúde e a publicação em loopback do contêiner. Confirme os endpoints do provider e as credenciais fictícias. Compare `terraform show -json` do plano aprovado com o de um plano recém-gerado, incluindo configuração, state anterior, drift, valores planejados e ações. Guarde ambos em diretório privado. Qualquer diferença exige nova aprovação.

Na execução autorizada, o comando foi `terraform -chdir=terraform apply -input=false -no-color "$approved"`, com o ambiente isolado e endpoint local da seção anterior. O plano aprovado já foi consumido. Numa nova intervenção, gere um plano novo e obtenha autorização para o arquivo e hash correspondentes.

```bash
bucket=devops-lab-relatorios
s3_local 4566 head-bucket --bucket "$bucket"
s3_local 4566 get-bucket-versioning --bucket "$bucket"
s3_local 4566 get-bucket-tagging --bucket "$bucket"
s3_local 4566 list-object-versions --bucket "$bucket" --prefix inc001-recovery/evidence.txt
terraform -chdir=terraform state list
```

Espere `Enabled` e as tags `Name=devops-lab-relatorios`, `Environment=dev` e `ManagedBy=Terraform`. O state deve conter os dois endereços descritos nos resultados. Com o ambiente isolado, o plano deve retornar código 0. Após reinício gracioso com `docker restart -t 30 ministack`, repita as consultas, baixe as duas versões e compare os hashes. O bucket `lab-bucket` está fora do escopo e deve permanecer ausente.

## Teste isolado de interrupção e restauração

Reserve duas portas de loopback e quatro volumes novos. Use um par na origem descartável e outro na restauração. Use o mesmo digest do principal. Este teste não usa os volumes ativos. Grave duas versões de um objeto antes de parar a origem com `docker stop -t 30`. Com a origem parada e nenhum escritor ativo, arquive os dois volumes e valide o par com SHA-256. O exemplo usa as variáveis `image`, `state_volume`, `s3_volume`, `restored_state` e `restored_s3` com o digest e os nomes reservados.

```bash
umask 077
archive() {
  docker run --pull=never --rm --network none \
    --mount "type=volume,src=$1,dst=/volume,readonly" \
    --entrypoint /bin/sh "$image" -ec 'tar -C /volume -cf - .'
}
archive "$state_volume" >"$work/state.tar"
archive "$s3_volume" >"$work/s3.tar"
(cd "$work" && sha256sum state.tar s3.tar >SHA256SUMS && sha256sum -c SHA256SUMS)
restore_volume() {
  docker run --pull=never --rm -i --network none \
    --mount "type=volume,src=$1,dst=/volume" \
    --entrypoint /bin/sh "$image" \
    -ec 'test -z "$(ls -A /volume)"; tar -C /volume -xf -' <"$2"
}
restore_volume "$restored_state" "$work/state.tar"
restore_volume "$restored_s3" "$work/s3.tar"
```

Para testar queda abrupta em separado, religue a origem, crie outro bucket com versionamento e envie dados nele e no bucket anterior. Confira a leitura antes da queda. Use `docker kill --signal=KILL "$source_container"` **somente no descartável**, confirme código 137 antes de reiniciá-lo e compare metadados, IDs e bytes. No INC-001 os bytes recentes continuaram acessíveis, mas o bucket criado após o snapshot perdeu `Enabled`.

Inicie a restauração em outro contêiner e porta somente com os volumes restaurados. O aceite exige que o inventário corresponda ao ponto do backup e que a API retorne versionamento, IDs de versão e hashes do ensaio. Um arquivo tar íntegro confirma o transporte do backup. A leitura via S3 confirma que a aplicação consegue restaurá-lo.

## Checklist de encerramento do INC-001

- Confirmar a recuperação do escopo aprovado com bucket, tags, versionamento e plano sem mudanças após reinício gracioso. Evidência registrada.
- Confirmar integridade das duas versões sintéticas e restauração de um par de volumes em ambiente isolado. Evidência registrada.
- Aceitar formalmente a indisponibilidade das versões históricas sem backup identificado, a exclusão de `lab-bucket` do escopo e o risco de perda de metadados após queda abrupta.
- Definir responsável, frequência de backup do par de volumes e objetivo de perda de dados aceitável. Manter cópia em armazenamento separado do disco do WSL e repetir o ensaio de restauração.
- Registrar o aceite do Tech Lead antes de encerrar o incidente ou iniciar outro componente.

## Política operacional inicial do MiniStack

| Item | Política do laboratório |
| --- | --- |
| Responsável | Operador do laboratório |
| Frequência | Diariamente e antes de mudanças estruturais |
| Retenção | 7 dias |
| RPO | Meta proposta de 24 horas, ainda sem comprovação |
| RTO | Meta proposta de 60 minutos, ainda sem comprovação |
| Integridade | SHA-256 para os dois arquivos. Verificar antes da restauração |
| Ensaio de restauração | Semanal, em volumes novos e instância isolada |
| Armazenamento | Par consistente dos dois volumes, fora do Git e preferencialmente fora do disco virtual WSL |

Suspenda gravadores, faça parada graciosa e copie os dois volumes no mesmo ponto de recuperação. Preserve o manifesto de hashes com o par e volte a servir após a captura. Registre data, duração, integridade e resultado da restauração. Um backup anterior a mudança estrutural segue a mesma regra. A retenção orienta as próximas execuções do operador.
