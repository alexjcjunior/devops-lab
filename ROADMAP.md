# Roadmap do devops-cloud-gitops-lab

## Inventário inicial

- A pasta de trabalho é `~/devops-lab`. O Git no WSL informou que ela ainda não é um repositório.
- `ministack/docker-compose.yml` define o MiniStack com a imagem `ministackorg/ministack:latest`, publicação em `127.0.0.1:4566` e sem volume explícito. Verificar persistência antes de recriar o contêiner.
- `terraform/` contém configuração, lockfile, state local, backup e dois planos salvos. O provider AWS está travado em 6.74.0. A configuração usa S3 path-style e endpoints locais para S3, EC2, IAM, STS e SQS. DynamoDB ainda precisa de endpoint explícito.
- `terraform state list` retornou `aws_s3_bucket.relatorios` e `aws_s3_bucket_versioning.relatorios`. A configuração solicita versionamento habilitado. O bucket manual `lab-bucket` foi informado pelo responsável e não aparece no state.
- `app/`, `kubernetes/`, `argocd/` e `monitoring/` estão vazios. A inspeção confirmou arquivos e endereços no state, sem consultar a disponibilidade do MiniStack ou os buckets em execução.

## Sequência de implementação

Cada etapa termina com revisão e aprovação antes de iniciar a próxima. Registrar versões, comandos, resultado observado e limitações. Usar os desafios para praticar o diagnóstico de forma reversível.

| Etapa | Entrega e decisão técnica | Testes e critérios de aceite | Desafio |
| --- | --- | --- | --- |
| 1. Baseline local | Criar proteção Git na raiz antes de inicializar o repositório, manter o lockfile e inventariar versões. Documentar backup protegido do state e testar persistência do emulador em instância descartável antes de fixar sua imagem. | Validar Compose e Terraform, checar regras com `git check-ignore`, consultar os dois buckets e o versionamento com AWS CLI local. Conferir que state, backups, planos e credenciais ficam fora do índice. | Explicar como verificar arquivos já rastreados e por que ignorá-los não os remove do índice. |
| 2. Infraestrutura como código | Extrair S3 para módulo com blocos `moved` no módulo raiz para ambos os endereços. Criar módulos reutilizáveis de IAM, SQS e DynamoDB com exemplos e endpoint local explícito. Avaliar VPC e EC2 depois, conforme operações suportadas pela versão fixada. | Validar módulos e revisar um plano novo da migração, isolado das adições. Aceite da migração exige os dois movimentos e zero criação, atualização ou destruição. Após aprovação de apply, confirmar endereços e versionamento. Testar operações suportadas para IAM, SQS e DynamoDB em recursos isolados. Registrar lacunas do emulador. | Explicar quando usar `moved` e quando usar importação, tomando os dois buckets como exemplo. |
| 3. API e contêiner | Criar API FastAPI para gravar, listar e consultar relatórios no S3. Definir contratos e limites de entrada. Configurar cliente com credenciais fictícias, endpoint local obrigatório e path-style. Expor liveness e readiness. Fixar dependências e usar imagem de execução mínima com usuário sem privilégios. | Rodar testes unitários e de integração com o MiniStack, cobrindo fluxo de relatórios, entradas inválidas e falha de S3. Validar health checks, inicialização com configuração válida e rejeição de endpoint externo. | Investigar por que o processo pode estar vivo quando o S3 está indisponível. |
| 4. Kubernetes e Helm | Subir um cluster local de um nó, começar com uma réplica e declarar requests, limits e probes. Criar manifests e Helm Chart. Expor a API localmente via Nginx. Verificar a rota dos pods ao MiniStack por rede privada do laboratório, mantendo o binding do host em loopback. | Rodar lint e renderização do chart, verificar rollout, probes e limites. Exercitar o fluxo HTTP via Nginx e confirmar leitura e escrita no MiniStack a partir do pod. | Diferenciar problemas de DNS, conexão e resposta HTTP a partir de um pod. |
| 5. GitLab CI e Trivy | Definir estágios de teste, build, scan e publicação. Fixar ferramentas e imagens. Definir política de bloqueio do scan e configurar publicação por commit com credenciais de registry protegidas. A publicação remota depende de aprovação. | Validar pipeline e rodar etapas locais ou em runner autorizado. Demonstrar bloqueio de publicação diante de falha de teste ou scan. Após aprovação, confirmar digest no registry. | Explicar a diferença entre uma tag de commit e um digest para rastreabilidade. |
| 6. GitOps | Instalar ArgoCD com configuração leve. Declarar Application apontando para o Helm Chart e referenciar a imagem publicada por digest. Começar com sincronização manual, sem prune automático. | Conferir sync e health. Demonstrar mudança de versão pelo Git e rollback por reversão do commit, com fonte Git autorizada. | Explicar o que acontece se alguém editar um Deployment diretamente no cluster. |
| 7. Observabilidade | Coletar métricas da API e do cluster com Prometheus, logs estruturados com Loki e dashboards no Grafana. Começar com retenção curta, limites de recursos e baixa cardinalidade. | Gerar tráfego e validar métricas de volume, erros e latência. Localizar logs relacionados e confirmar comportamento do alerta sob falha controlada. Medir uso de memória e disco antes de ampliar a retenção. | Distinguir erros da API de indisponibilidade do armazenamento usando métricas e logs. |
| 8. Operação e portfólio | Criar runbooks, realizar simulações reversíveis e registrar postmortems com evidência, impacto, cronologia e ações. Consolidar README com Mermaid, instalação, demonstração e limitações da emulação. | Seguir a documentação em ambiente isolado, reproduzir o fluxo de relatórios e validar a recuperação de uma falha induzida. Revisar arquivos destinados ao Git e registrar resultados reais. | Executar um runbook usando apenas os sintomas e anotar os passos que faltam. |

## Decisões para revisão

- Usar o state local existente como ponto de partida. Antes de migrar endereços, criar um backup fora do Git e revisar o plano junto com o responsável. Os planos já salvos ficam protegidos e não servem como evidência de uma revisão nova.
- Manter o bucket manual fora da migração. Qualquer importação exige decisão explícita de escopo.
- Usar somente endpoints locais para APIs AWS. Validar cada endpoint antes de adicionar um serviço. Se VPC ou EC2 tiverem suporte parcial, registrar as operações comprovadas e manter as demais fora do fluxo padrão.
- Considerar kind para o cluster de um nó por reaproveitar o Docker. Definir versões e orçamento de recursos após medir a baseline no WSL2. Subir a observabilidade por último e ajustar retenção antes de aumentar componentes.
- Separar a execução local da publicação remota. GitLab e seu registry são destinos opcionais até aprovação. Downloads de ferramentas e imagens são distintos de chamadas a APIs AWS.

## Aceite desta etapa

Confirmar que o inventário corresponde ao laboratório e aprovar a sequência. A entrega desta etapa consiste em `ROADMAP.md` e `AGENTS.md`. Os testes funcionais e qualquer mudança de infraestrutura ficam para as etapas aprovadas.


## Baseline executada em 26/11/2026

| Verificação | Resultado observado |
| --- | --- |
| Ambiente WSL | Git 2.43.0, Terraform 1.17.2, AWS CLI 2.42.3, Docker 29.10.1 e Compose 5.8.0. O WSL reportou 15 GiB de RAM e 4 GiB de swap. |
| Git local | `git init -b main` inicializou o repositório. `git check-ignore -v` confirmou as regras para o state, backup, ambos os planos, `.env` e `.aws/credentials`. `git ls-files --cached` retornou um índice vazio. O lockfile aparece como elegível em `git status`. |
| Configuração | `docker compose -f ministack/docker-compose.yml config --quiet`, `terraform -chdir=terraform fmt -check` e `terraform -chdir=terraform validate -no-color` passaram. |
| State | `terraform -chdir=terraform state list` listou o bucket gerenciado e o recurso de versionamento. |
| S3 local | Com ambiente isolado, região `us-east-1`, credenciais fictícias iguais às do provider e endpoint `http://127.0.0.1:4566`, `s3api list-buckets` retornou `[]`. `s3api get-bucket-versioning --bucket devops-lab-relatorios` retornou `NoSuchBucket`. |
| Persistência | Uma instância descartável da mesma imagem em `127.0.0.1:14566`, sem volume de dados configurado, aceitou `create-bucket` e `head-bucket`. Após reinício, `list-buckets` retornou `[]` e `head-bucket` retornou 404. O teste demonstra perda nessa configuração, sem estabelecer a causa da divergência do ambiente principal. |

A imagem em execução tinha a referência `ministackorg/ministack@sha256:e4df975ccacaf75363b297cc0aad5770752f99857160b5d4a1a97f8d1554f443`. O contêiner principal e o Compose foram preservados. A fixação da imagem no Compose deve acompanhar a estratégia de persistência verificada, pois uma atualização da definição pode levar à recriação no próximo `docker compose up`.

**Aceite parcial.** A validação local da configuração e a proteção no Git passaram. A verificação dos buckets e da persistência falhou. Antes de migrar endereços Terraform, investigar a recuperação dos dados do emulador e confirmar o bucket gerenciado e seu versionamento. Qualquer recriação de recursos ou aplicação de plano exige aprovação.

O backup existente permanece protegido pelas regras do Git. Antes de uma migração aprovada, copiar o state para um diretório privado no WSL, fora do repositório, com `umask 077`, e comparar a cópia com o original usando `cmp -s`. Uma cópia do state preserva o registro do Terraform. Os objetos S3 exigem um backup do armazenamento do emulador.

## INC-001 — 26/11/2026

A mitigação de persistência passou em instância descartável, incluindo reinício, recriação e comparação de SHA-256 para duas versões de um objeto. O plano Terraform novo confirmou a divergência com duas criações propostas. Os artefatos locais foram protegidos e o state recebeu backup privado verificado. A baseline principal segue pendente de recuperação aprovada. Consulte [as evidências](docs/TEST_RESULTS.md) e [o plano de recuperação](docs/postmortems/INC-001.md).



### Corte controlado do INC-001

A porta `4566` agora é atendida pelo MiniStack persistente com imagem por digest e volumes externos. O contêiner original está preservado para rollback. O plano pós-corte, salvo fora do Git com permissão `0600`, propõe apenas a criação do bucket gerenciado e de seu versionamento. INC-001 segue aberto. A baseline e os demais componentes aguardam a recuperação e o aceite. Consulte o [runbook](docs/runbooks/ministack-recovery.md), o [postmortem](docs/postmortems/INC-001.md) e os [resultados](docs/TEST_RESULTS.md).

### Validação da recuperação do INC-001

O plano pós-corte aprovado foi aplicado e o bucket gerenciado voltou com versionamento e tags. O plano ficou sem mudanças após a aplicação e após reinício gracioso. `lab-bucket` permanece ausente conforme decisão de escopo. O ensaio isolado restaurou duas versões de um backup dos volumes e mostrou perda da configuração de versionamento de um bucket criado após o último snapshot em caso de `SIGKILL`. O incidente aguarda aceite formal do Tech Lead. Os demais componentes seguem suspensos. [Resultados](docs/TEST_RESULTS.md) · [Critérios de encerramento](docs/runbooks/ministack-recovery.md#checklist-de-encerramento-do-inc-001)

### Encerramento do INC-001 e abertura da fase Terraform Modular

O Tech Lead encerrou o incidente para o laboratório e aceitou o risco residual. A política de backup está no runbook. A implementação Terraform Modular está autorizada. Os planos de migração e de criação aguardam revisão independente antes de qualquer aplicação.

### Terraform Modular — implementação e planos para revisão

Os módulos S3, IAM, SQS e DynamoDB, os endpoints explícitos de loopback, o Makefile e o guia técnico foram implementados. A raiz S3 gerou plano com dois movimentos e zero criações, alterações ou destruições. A raiz independente de serviços gerou plano com três criações e nenhuma alteração ou destruição. As operações de API previstas foram testadas em instância descartável. O state S3 continua com os endereços originais até aplicação aprovada. O próximo ponto de controle é revisar separadamente os dois planos e, após aprovação, validar o state e os serviços pelo Terraform. [Evidências](docs/TEST_RESULTS.md) · [Guia dos módulos](docs/terraform-modules.md)

### Terraform Modular — aplicada e validada

A migração S3 e a criação dos serviços foram aplicadas separadamente. O bucket, as tags e as versões foram preservados. IAM, SQS e DynamoDB foram verificados no MiniStack e as duas raízes convergiram sem alterações. A implementação da aplicação Python foi autorizada após esses testes.

### Aplicação de relatórios assíncronos — implementada e validada

A API, o worker, as imagens Docker e o Compose foram entregues. O fluxo principal completou upload, publicação, processamento, registro de status e download com integridade verificada. Os ensaios isolados cobriram duplicidade, limite de tentativas e indisponibilidade com recuperação. A API está publicada no loopback. A fase aguarda revisão e as etapas de Kubernetes, Helm e ArgoCD continuam pendentes. [Contrato da API](docs/reports-api.md) · [Resultados](docs/TEST_RESULTS.md)

### Kubernetes e Helm — implementados e validados

Cluster Kind `devops-lab` de um nó, namespace `reports` e release Helm `reports`. A API e o worker usam os serviços do MiniStack existente via rede Docker privada e EndpointSlice. O Nginx publica a API em loopback na porta 18081. O Compose continua disponível como alternativa na porta 8080.

Passaram validação dos manifests, rollout, substituição de pod, escala para duas réplicas, upload concorrente idempotente e download com SHA-256. As duas raízes Terraform ficaram sem mudanças e os contêineres e volumes existentes foram preservados. A revisão desta fase antecede qualquer etapa de CI, GitOps ou observabilidade. [Guia](docs/kubernetes.md) · [Resultados](docs/TEST_RESULTS.md)

### GitLab CI/CD e Trivy — implementado, publicação bloqueada

Pipeline de validação, testes, builds por SHA de commit, scans, SBOM e publicação manual protegida. A validação local, os 20 testes pytest e os dois builds passaram. Trivy completou os scans e bloqueou com 301 ocorrências HIGH/CRITICAL somadas por relatório. Nenhum achado de segredo foi retornado e nenhuma exceção está ativa. GitLab CI Lint remoto, runners, remediação de achados e aprovação de publicação continuam pendentes. O cluster e os serviços do laboratório foram preservados. [Guia do pipeline](docs/gitlab-ci.md) · [Evidências](docs/TEST_RESULTS.md)

### GitOps e monitoramento básico — concluídos no laboratório

Argo CD sincroniza o chart por Git interno e corrige drift sem prune. Prometheus e Grafana coletam e exibem as métricas básicas. As interfaces usam portas locais e a publicação de imagens continua bloqueada enquanto as [pendências SEC-001](docs/security/SEC-001.md) estiverem abertas. [Comandos e arquitetura](README.md#gitops-e-monitoramento-local)
