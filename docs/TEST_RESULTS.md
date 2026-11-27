# Resultados de testes

## INC-001 — 26/11/2026

| Verificação | Status | Evidência |
| --- | --- | --- |
| Armazenamento recuperável no principal | FALHOU | Zero arquivos nos caminhos de dados e mounts examinados, sem diretório padrão de snapshots. Nenhuma cópia externa foi verificada. |
| Persistência sem `PERSIST_STATE` explícito | FALHOU | Com alias e dados em disco, após `docker restart -t 30` o `HeadBucket` respondeu. A validação de versionamento `Enabled` falhou e o ensaio parou nessa etapa. |
| Bucket e duas versões antes do reinício | PASSOU | `create-bucket`, `put-bucket-versioning`, dois `put-object` da mesma chave e verificação S3 no endpoint `127.0.0.1:14566`. |
| Reinício gracioso | PASSOU | Mesmo ID do contêiner, snapshot `s3.json` presente, três arquivos no volume S3, bucket acessível, `Enabled` e mesmos dois IDs de versão. |
| Recriação com os mesmos volumes | PASSOU | ID mudou de `fdc77f956b79` para `6a223a2fa8a9`. Bucket acessível, `Enabled` e mesmos dois IDs de versão. |
| Integridade dos downloads | PASSOU | `sha256sum` e `cmp` nos originais e downloads das três fases, incluindo a leitura sem ID da versão mais recente. |
| Proteção dos artefatos | PASSOU | State, backup existente e dois planos em `0600`. Backup novo em `~/devops-lab-INC-001.OMLgoIxY/terraform.tfstate` com modo `0600`, diretório `0700` e conteúdo idêntico após o plano. |
| Diagnóstico do drift | PASSOU | `terraform -chdir=terraform plan -input=false -no-color -detailed-exitcode` no endpoint local retornou 2 com `2 to add, 0 to change, 0 to destroy`. Log protegido junto ao backup. |
| Recuperação do ambiente principal | BLOQUEADO | Aguarda aprovação de corte e recuperação. |
| Queda abrupta e restauração de backup de volumes | NÃO TESTADO | Ensaio cobriu somente desligamento gracioso. |

### Versões e hashes

| Versão | VersionId | SHA-256 do original e dos downloads nas três fases |
| --- | --- | --- |
| Inicial | `8f6d337c-ee36-4099-a0d6-35c5c9548066` | `97b3fc3e4f220e58693e1688f487f39f68430deaedce4b6e040bd925e827b25a` |
| Mais recente | `933ac746-3723-4e00-858a-58591ac3b763` | `b72ee1ac9d4868ec871f8160b631dd9368aec978533c5995e886f63dda1473da` |

O ensaio usou o bucket `inc001-versioned-probe`, a chave `evidence.txt` e os volumes `inc001-state-EcoDQ5H7` e `inc001-s3-EcoDQ5H7`. Os dois volumes do primeiro ensaio também foram preservados. Os arquivos de teste e downloads estão em `~/devops-lab-INC-001-verified.EcoDQ5H7`.

Na reprodução, executar `head-bucket`, `get-bucket-versioning`, `list-object-versions` e `get-object --version-id` antes e depois de cada transição. Fazer todas as consultas com as credenciais fictícias e o endpoint isolado. Comparar também o download sem ID com o original da segunda versão. O ID do contêiner deve permanecer no reinício e mudar na recriação. Veja o [postmortem](postmortems/INC-001.md) para a hipótese e o plano de recuperação.


## INC-001 — Corte controlado em 26/11/2026

| Verificação | Status | Evidência |
| --- | --- | --- |
| Busca por backups S3 externos | PASSOU | Inventário de contêineres e volumes, inspeção de caminhos no original, busca nominal no WSL e no perfil Windows. Foram encontrados backups do state e artefatos sintéticos. Nenhum backup S3 dos buckets originais foi identificado. |
| Integridade na candidata | PASSOU | `create-bucket`, `put-bucket-versioning`, dois `put-object`, duas leituras por ID e uma sem ID na porta `14566`. Após `docker restart -t 30`, o bucket e o status `Enabled` permaneceram. |
| Corte para `4566` | PASSOU | Novo ID `60ded44dba83` em estado `healthy`, com port mapping em loopback. AWS CLI listou `inc001-cutover-probe`. As duas versões e os hashes passaram após o corte com os mesmos volumes. |
| Preservação | PASSOU | Original `8b4897c56ebf` e candidata `023e41885ff0` parados com código 0. State atual idêntico aos dois backups externos pelo `cmp`. |
| Plano pós-corte | PASSOU | Terraform retornou código 2. `terraform show -json` confirmou somente `create` para `aws_s3_bucket.relatorios` e `aws_s3_bucket_versioning.relatorios`. Resumo `2 to add, 0 to change, 0 to destroy`. |
| Artefato do plano | PASSOU | `~/devops-lab-INC-001-cutover.UgTJZgpr/post-cutover.tfplan`, modo `0600`, diretório `0700`. SHA-256 `4ceac27270d883b8239625b00c213f19fb4d4e17901ba32cfc64ab06fbb8678c`. |
| Recuperação dos buckets originais | BLOQUEADO | Recriação do gerenciado aguarda revisão do plano e autorização separada. Bucket manual e restauração de objetos aguardam decisão própria. |
| Rollback durante o corte | NÃO TESTADO | O corte passou sem acioná-lo. O [runbook](runbooks/ministack-recovery.md) registra o procedimento. |

| Versão da chave `evidence.txt` | VersionId | SHA-256 antes do corte, após reinício e após o corte |
| --- | --- | --- |
| Primeira | `68860123-f52f-4412-959a-aeb64a657293` | `0768750e9431317d32b161f6748e99c357e80d005e4ce2a3667accf06a74b347` |
| Mais recente | `39707b54-5af8-447d-b2a5-a0ab7dd001f7` | `b152e673105f117373e165c086dc95402c62c57a582e275afb43b27a572c9015` |

Os downloads sem ID corresponderam à versão mais recente em cada fase. Os arquivos de evidência e o log do plano ficaram no diretório privado do corte.

## INC-001 — Aplicação e validação em 26/11/2026

| Verificação | Status | Evidência |
| --- | --- | --- |
| Pré-validação do plano | PASSOU | Hash aprovado `4ceac27270d883b8239625b00c213f19fb4d4e17901ba32cfc64ab06fbb8678c`; comparação do Compose, contêiner, state e JSON do plano novo. Provider e AWS CLI confinados a loopback com credenciais fictícias. |
| Aplicação do plano aprovado | PASSOU | `terraform apply -input=false -no-color <post-cutover.tfplan>` retornou `2 added, 0 changed, 0 destroyed`. `state list` confirmou `aws_s3_bucket.relatorios` e `aws_s3_bucket_versioning.relatorios`. State e backup existentes em `0600`. |
| S3 e escopo | PASSOU | Listagem retornou `devops-lab-relatorios` e a sonda `inc001-cutover-probe`. `lab-bucket` ausente por escopo. Bucket gerenciado com `Enabled`, `Environment=dev`, `Name=devops-lab-relatorios` e `ManagedBy=Terraform`. |
| Planos de convergência | PASSOU | `plan -detailed-exitcode` retornou código 0 e `No changes` após o apply e após o reinício gracioso. |
| Integridade e reinício gracioso | PASSOU | `docker restart -t 30 ministack` preservou o ID `60ded44dba83` e retornou a `healthy`. Duas versões da chave `inc001-recovery/evidence.txt` e a leitura sem ID conferiram antes e depois. |
| Queda abrupta isolada | FALHOU para durabilidade completa | Origem descartável na `14567`, `docker kill --signal=KILL` e código 137. O bucket do snapshot manteve `Enabled` e os três IDs consultados. O novo bucket criado após o snapshot continuou listado e seu objeto manteve os bytes, mas o status de versionamento passou de `Enabled` configurado antes da queda para `None` na consulta. |
| Backup e restauração isolados | PASSOU | Após parada graciosa, volumes arquivados separadamente em `state.tar` e `s3.tar`. `sha256sum -c` passou antes da restauração em dois volumes vazios. O contêiner restaurado na `14568` listou apenas o bucket do snapshot, retornou `Enabled` e manteve as duas versões e o hash do download sem ID. |
| Falha do disco WSL e restauração do principal | NÃO TESTADO | O ensaio usou dados sintéticos, a mesma imagem e novos volumes locais. Os contêineres de teste foram parados e os volumes mantidos. |

| Chave e fase | VersionId | SHA-256 confirmado |
| --- | --- | --- |
| Principal, versão 1 | `09f6b2ec-661f-4ce4-a2af-0886473b764b` | `9b7b2d9996de324fd669fca9689eee145e1f099ed5fe697d2a0ce41c057b583d` |
| Principal, versão 2 e leitura mais recente | `7f8e9373-2fca-41fa-80b2-9e08d932d1e7` | `551a437fca653ebf311a58883384f11bbad64269eadac4e9d73b7168ad4ed3c2` |
| Restauração, versão 1 | `8659aae6-06a4-461d-a78e-79f0728cca5f` | `a02c8f40b60f8a70147b2aaa170a299918da2696c48698de37ca351dc66da6f9` |
| Restauração, versão 2 e leitura mais recente | `947cb784-f359-4308-b2ef-c3cbfce76277` | `6320148529d411e651903f3278e14e42f0cad7e128c750dda58f29a7c9434827` |

Os arquivos privados, logs do Terraform e downloads do principal estão em `~/devops-lab-INC-001-recovery.zKuzyvNy`. As evidências da queda e restauração estão em `~/devops-lab-INC-001-restore.4aCKcTKM`. Os arquivos `state.tar` e `s3.tar` ficaram em `0600` e seus hashes foram `e30f81b2637c5a2add95302086d55362250d2cf1b741e201f152b243a64e3a4b` e `281a041ece914b813173c1c9a0b6517f7374966c72be8e778d91dec26a405354`, respectivamente.

## Aceite formal do INC-001

O Tech Lead aprovou o encerramento para o laboratório. Os ensaios anteriores comprovam integridade no reinício gracioso e restauração do par de volumes em instância isolada. O histórico não estava disponível e `lab-bucket` permanece fora do escopo. A perda de metadados após queda abrupta foi aceita. RPO de 24 horas e RTO de 60 minutos são metas ainda não medidas.

## Terraform Modular — 26/11/2026

| Teste | Status | Evidência |
| --- | --- | --- |
| Formatação e inicialização | PASSOU | `terraform fmt -recursive terraform` e `fmt -check -recursive`. As duas raízes inicializaram com lockfile em modo somente leitura e provider local 6.74.0. |
| Validação e smoke S3 | PASSOU | `terraform validate -no-color` nas duas raízes. `make test` confirmou o bucket `devops-lab-relatorios` e `Enabled`. GNU Make 4.3 foi executado de um pacote Ubuntu extraído em diretório privado, sem instalação global. |
| Migração S3 com refresh | PASSOU | Plano salvo retornou código 2 e `0 to add, 0 to change, 0 to destroy`. Os dois endereços em `terraform/moved.tf` aparecem como `previous_address` no JSON e ambos têm ação `no-op`. Sem alteração de outputs da raiz. |
| Refresh do S3 | OBSERVADO | O primeiro verificador rejeitou qualquer entrada de `resource_drift`. A inspeção específica confirmou uma única diferença, `versioning.enabled` de `false` para `true` no estado agregado do bucket. A AWS CLI confirmou `Enabled`. Os dois recursos ficaram com ação `no-op`. O planejamento não gravou esse refresh no state. |
| Criação dos serviços | PASSOU no planejamento | `terraform -chdir=terraform/services plan` retornou código 2 e `3 to add, 0 to change, 0 to destroy`. O JSON contém só criação de `module.reports_role.aws_iam_role.this`, `module.reports_queue.aws_sqs_queue.this` e `module.reports_table.aws_dynamodb_table.this`. Consultas IAM, SQS e DynamoDB no principal retornaram listas vazias para os nomes planejados. |
| API S3 no descartável | PASSOU | `CreateBucket`, `HeadBucket`, gravação e leitura de tags, estados de versionamento `Enabled` e `Suspended`. |
| API IAM no descartável | PASSOU | Criação e leitura de role com trust policy e tags. Leituras de políticas inline e anexadas retornaram listas vazias. |
| API SQS no descartável | PASSOU | Criou fila Standard com tags, visibilidade de 30 s e retenção de 345600 s. Leu atributos e tags e recebeu a mensagem sintética. O endpoint da fila retornado apontou para `127.0.0.1:14569`. |
| API DynamoDB no descartável | PASSOU | Criou tabela `PAY_PER_REQUEST` com chave `report_id` do tipo `S`. `DescribeTable` retornou `ACTIVE`, tags legíveis, e o item escrito foi lido com consistência forte solicitada. |
| State e contêineres preservados | PASSOU | `cmp` confirmou o state S3 idêntico ao backup pré-migração. `state list` manteve os dois endereços originais. A raiz de serviços segue sem state. Principal saudável e original e candidata preservados. |
| Aplicação e ciclo de vida dos serviços pelo provider | NÃO TESTADO | Depende da aprovação dos planos. Exclusão, IAM `AssumeRole`, DynamoDB com tipos `N` ou `B`, VPC e EC2 não foram exercitados. |

`make test-compat` reproduziu as quatro verificações de API no MiniStack 1.5.44 isolado. Código de saída 0. O log privado do alvo ficou em `~/devops-lab-terraform-compat.V3kPjwGM/compat.log`. A auditoria não usou APIs AWS públicas. `make -n plan-migration plan-services` confirmou os diretórios distintos. Os planos foram executados diretamente com `terraform plan -input=false -no-color -detailed-exitcode -out=...`.

| Plano para revisão | SHA-256 |
| --- | --- |
| `migration.tfplan` | `72c755984ec4451d52963fde00cd65ca67de0c67972156a81111e2a95880c2de` |
| `services.tfplan` | `f915d155a44cd7376d24f1ca6c09d4fc730ec7e45c223070b24b4bae998066ef` |

Os planos, logs e backup `pre-migration.tfstate` estão em `~/devops-lab-terraform-modular.oFjCRhix/`. Diretório com modo `0700`, backup e planos com modo `0600`. Nenhum plano foi aplicado.

## Terraform Modular — aplicação sequencial em 26/11/2026

- Os dois SHA-256 aprovados passaram. Planos novos foram comparados com os aprovados em JSON, incluindo configuração, state anterior, drift, ações e outputs. Seis endpoints de loopback por raiz e credenciais fictícias foram verificados. Backup pré-migração em diretório privado `~/devops-lab-modular-apply.jzfYeoJ7`, com state em `0600`.
- A aplicação S3 retornou `0 added, 0 changed, 0 destroyed`. Os endereços agora são `module.relatorios.aws_s3_bucket.this` e `module.relatorios.aws_s3_bucket_versioning.this`. Inventário de versões e tags permaneceram idênticos por `cmp`. Os hashes das versões `09f6b2ec-661f-4ce4-a2af-0886473b764b` e `7f8e9373-2fca-41fa-80b2-9e08d932d1e7` coincidiram com os hashes do INC-001 antes e depois. Versionamento permaneceu `Enabled`. Plano intermediário retornou `No changes`.
- Só então o plano de serviços criou três recursos e registrou seus endereços na raiz independente. AWS CLI confirmou a role `devops-lab-relatorios-role`, a fila com visibilidade de 30 s e retenção de 345600 s e a tabela `devops-lab-relatorios-indice` em `ACTIVE`. A mensagem sintética foi enviada, recebida e confirmada. A gravação e leitura consistente do item de teste `modular-smoke-jzfYeoJ7` conferiram.
- Ambos os planos finais retornaram código 0 e `No changes`. Os dois states ficaram em `0600`. Nenhuma chamada foi feita à AWS real.

## Aplicação de relatórios — 26/11/2026

| Teste | Resultado | Evidência |
| --- | --- | --- |
| Build e configuração | PASSOU | `docker compose -f app/compose.yml config --quiet`, build dos três alvos e `pip check`. API e worker com UID/GID `10001:10001`, base Python por digest e dependências fixadas. |
| Pytest unitário | PASSOU | 16 testes. Cobrem upload, entradas inválidas, corpo em chunks acima do limite, métricas, recusa de endpoint externo, leases, deduplicação e limite de retry. A primeira execução falhou por falta de diretório temporário gravável. O alvo de testes passou com `tmpfs` em `/tmp`. API e worker continuam com raiz somente leitura. |
| Integração isolada | PASSOU | Upload HTTP 202, bytes e versão em S3, mensagem consumida e status `complete` no DynamoDB. Uma entrega duplicada não aumentou o número de tentativas. Reenvio idêntico manteve uma única versão e alteração de conteúdo com o mesmo UUID retornou 409. |
| Retry real do worker | PASSOU | Mensagem com versão S3 inexistente transitou por duas reentregas e chegou a `failed` na terceira tentativa, com logs estruturados. |
| Indisponibilidade isolada e recuperação | PASSOU | Parada apenas do MiniStack descartável. Liveness 200, readiness e upload 503. Worker permaneceu ativo e registrou backoff de 1, 2 e 4 s. Readiness retornou 200 após reiniciar a instância. O primeiro roteiro selecionou testes de todas as fases por coincidência do nome do arquivo. a seleção passou a usar os IDs exatos do pytest. |
| Fluxo no principal | PASSOU | Relatório sintético `9c12cd8d-6d1e-403d-a8bb-fdb65d5e62aa`, 21 bytes. A API retornou `queued` e depois `complete` em uma tentativa. Listagem, download e `/metrics` responderam. SHA-256 `320b44c3dc0935641b20d966b5a024f361bcbd1f89acaa123d23c1c6cd80e8a2` conferiu com o download. |
| Preservação e fronteira AWS | PASSOU | O MiniStack principal manteve o ID `60ded44dba83` e o estado saudável. Compose reutiliza a rede privada e os recursos existentes. Testes AWS utilizaram endpoints locais. A validação IAM cobre operações emuladas, sem comprovar enforcement de políticas, STS ou autenticação de clientes da API. |

O relatório sintético ficou no principal para inspeção. O SDK emitiu um aviso de depreciação de `datetime.utcnow` nos testes. Trivy, carga concorrente e falha parcial de cada dependência individualmente ficaram fora deste ensaio. A indisponibilidade verificada foi a parada do emulador compartilhado pela API e pelo worker.

A repetição final do roteiro isolado registrou quatro testes aprovados em três fases. O log protegido está em `~/devops-lab-app-final.cgYFetMP/integration.log`. Na amostra ociosa de `docker stats`, a API usou 60,26 MiB de 256 MiB e o worker usou 42,82 MiB de 192 MiB.

## Kubernetes e Helm — 27/11/2026

| Verificação | Resultado | Evidência |
| --- | --- | --- |
| Inventário WSL | PASSOU | 8 CPUs lógicas, 15 GiB RAM, cerca de 14 GiB disponíveis, 4 GiB swap sem uso e 952 GiB aparentes livres no filesystem Linux antes do cluster. |
| Ferramentas e nó | PASSOU | SHA-256 dos downloads oficiais de Kind v0.30.0, kubectl v1.34.0 e Helm v3.19.0. `devops-lab-control-plane` Ready no Kubernetes v1.34.0, sem IP externo. |
| Images Kind | PASSOU | As imagens da API, worker e Nginx foram carregadas localmente. A primeira importação do índice OCI falhou com digest ausente. O build de plataforma única amd64 sem atestados no índice passou no segundo ensaio. |
| Helm e manifests | PASSOU | `helm lint` sem erros, `helm template` e `kubectl apply --dry-run=server --validate=strict` passaram no namespace restrito. Release `reports` revisão 1. |
| Rollout e exposição | PASSOU | API `reports-api-775c865d56-4z728`, worker `reports-worker-7d447b6954-js8zx` e Nginx `reports-nginx-7b47f8f9d-z56bf` ficaram `1/1 Running`, sem reinícios. `/health/live`, `/health/ready` e `/docs` retornaram HTTP 200 na porta 18081. |
| Conectividade privada | PASSOU | `Backend().ready()` executado dentro do pod de API e do worker confirmou `HeadBucket`, `DescribeTable` e acesso aos atributos da fila. Docker reportou bind do MiniStack exclusivamente em `127.0.0.1:4566`. |
| Substituição de pod | PASSOU | A exclusão controlada de `reports-api-775c865d56-kcrgm` foi seguida pelo pod `reports-api-775c865d56-4z728`, que ficou Ready. |
| Escala e idempotência | PASSOU | Duas réplicas da API ficaram prontas. Duas requisições concorrentes com o mesmo UUID retornaram 202. O relatório `7f724583-7b4c-4782-a982-e92496c5a734` chegou a `complete` em uma tentativa e a consulta S3 confirmou uma única versão. A API voltou para uma réplica após o teste. O proxy não foi instrumentado para identificar o pod que recebeu cada requisição. |
| Integridade do download | PASSOU | Relatório sintético de 20 bytes. Os bytes originais e baixados coincidiram e o SHA-256 confirmado foi `be9fd8ea2c91bf1826fd4dfc7d8cb99c5e194bebf65990e435ad2b2339a122d9`. |
| Terraform e preservação | PASSOU | Ambos os planos locais retornaram `No changes`. SHA-256 dos dois states, IDs, horários de início e mounts dos três contêineres MiniStack conferiram contra a baseline. Todos os volumes que existiam antes continuaram presentes. |
| Compose alternativo | PASSOU em configuração e regressão unitária | `docker compose config --quiet` e 16 testes unitários após integrar o Secret fictício. O fluxo HTTP desta fase foi exercitado pelo Kind. |

Amostra de consumo sem carga sustentada, usando `stats/summary` do kubelet com uma réplica da API.

| Componente | CPU | Working set |
| --- | ---: | ---: |
| API | 2,88 mCPU | 60,12 MiB |
| Worker | 2,31 mCPU | 43,11 MiB |
| Nginx | 0,05 mCPU | 1,90 MiB |

`docker stats --no-stream` mediu 768,6 MiB e 15,87% de CPU para o contêiner do nó Kind. A amostra não mede capacidade de pico. Logs privados de deploy, ensaio funcional e amostra do kubelet em `~/devops-lab-k8s-proof.AzGYrhkM/`. O ensaio deixou um relatório sintético para inspeção no backend compartilhado.

## GitLab CI/CD e Trivy — 27/11/2026

| Teste | Resultado | Evidência |
| --- | --- | --- |
| Estrutura do pipeline | PASSOU localmente | `python3 scripts/check-ci.py` validou YAML, estágios, dependências obrigatórias, lista de artefatos e a regra manual de publicação. CI Lint e execução remota ainda não realizados. |
| Terraform e Helm | PASSOU | `terraform fmt -check -recursive`, `init -backend=false -lockfile=readonly` e `validate` nas duas raízes. `helm lint` e `helm template` passaram. |
| Unitário e integração | PASSOU | 16 testes unitários e 4 de integração. Os quatro JUnit reportaram zero falhas e zero erros. O fixture isolado cobriu fluxo, retry, indisponibilidade e recuperação. |
| Build e integridade | PASSOU | API e worker construídos para amd64. Cada arquivo tem 62,5 MiB e foi verificado por SHA-256 antes do scan. Como o repositório local ainda não possuía commits, as tags locais usaram fingerprint `local-`. O YAML usa `CI_COMMIT_SHA` no GitLab. |
| Trivy e SBOM | PASSOU na execução | Trivy 0.76.0 oficial, checksum conferido. Scans de dependências, imagens, IaC e segredos concluíram. Dois SBOM CycloneDX com 127 componentes cada. |
| Política de segurança | BLOQUEADO | Gate retornou 1 com 301 ocorrências HIGH/CRITICAL, contadas por relatório. A marca que representava a publicação local não foi criada. Nenhuma exceção ativa. |
| Gate de teste negativo | PASSOU | Um pytest sintético falhou deliberadamente com código 1. O build simulado pela marca posterior não rodou. O grafo YAML exige sucesso de unit e integration para cada build. |
| Segredos e escopo dos artefatos | PASSOU no conteúdo testado | Relatórios redigidos de fonte e imagens ficaram vazios. Inspeção das duas imagens confirmou somente código e requisitos em `/app`, usuário `10001:10001` e ausência de env com nomes de credenciais. State e planos são ignorados pelo Git e ficam fora do contexto Docker e da lista de artefatos. `ci.sh publish` recusou execução fora do GitLab. |
| Preservação do laboratório | PASSOU | Os dois planos locais retornaram `No changes`. SHA-256 dos dois states e IDs, horários de início e mounts do MiniStack e do nó Kind conferiram. Os volumes anteriores permaneceram presentes. API, worker e Nginx Kubernetes continuaram Ready. |
| GitLab remoto e publicação | NÃO TESTADO | Nenhum projeto, Runner ou registry remoto foi configurado. Nenhuma imagem ou código foi publicado. |

### Achados bloqueadores

| Relatório | HIGH | CRITICAL | Exemplos |
| --- | ---: | ---: | --- |
| Dependências | 3 | 0 | Starlette 0.46.2, CVE-2025-62727, CVE-2026-48818 e CVE-2026-54283 |
| IaC | 6 | 0 | S3 AWS-0086, AWS-0087, AWS-0091, AWS-0093, AWS-0132 e SQS AWS-0096 |
| Imagem API | 137 | 9 | Pacotes Debian e Starlette |
| Imagem worker | 137 | 9 | Pacotes Debian e Starlette |

As imagens compartilham a mesma base. Os 301 registros bloqueadores incluem ocorrências duplicadas entre imagens e scan de dependências. A política considera também vulnerabilidades sem versão corrigida informada. Para liberar a publicação, será necessário revisar pins de Python e FastAPI/Starlette, reavaliar a base Debian por digest e tratar os achados IaC sem alterar a infraestrutura existente nesta fase. A lista de exceções permanece vazia.

Os relatórios locais estão em `ci-out/security`, JUnit em `ci-out/junit` e os arquivos de build em `ci-out/images`. O Git ignora `ci-out/` e `.ci-cache/`. O log privado da validação está em `~/devops-lab-ci-validation.AlKGDLqk/`. Um primeiro teste de configuração de segredos falhou com EOF e bloqueou antes do build. A execução corrigida usou as regras embutidas do Trivy.

## GitOps e monitoramento básico — 27/11/2026

- Argo CD v3.4.0 sincronizou a revisão interna `74ef290d78596c0872023ff1275cc57d5c7c4177` por Helm. A aplicação ficou `Synced/Healthy`. Alterar manualmente a escala para dois foi revertido pelo self-healing para uma réplica. O primeiro transporte, HTTP estático, retornou EOF no Argo CD. Git nativo somente leitura passou. O EndpointSlice já existente permanece excluído pelo padrão do Argo CD.
- Prometheus v3.5.0 mostrou targets `cadvisor` e `reports` como `up`. Consultas retornaram CPU e memória de API, worker e Nginx, taxa de requisições não nula após sondagem e uma réplica coletável. Grafana v12.3.0 respondeu com banco OK e o dashboard provisionado listou quatro painéis. A UI Argo CD retornou HTTP 200 via loopback. A readiness da API retornou `ready`.
- As tags dos Deployments de relatórios, hashes dos dois states, IDs, mounts e horários de início do MiniStack e do Kind conferiram com a baseline. Nenhum volume anterior foi removido. Não houve publicação ou alteração na política do Trivy.
