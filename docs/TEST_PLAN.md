# Plano de testes e auditoria inicial

Auditoria executada em 26/11/2026 no WSL2 Ubuntu 24.04. Os testes desta rodada se limitaram a leituras do repositório, do Docker e das APIs locais. O único acréscimo ao projeto foi este documento.

**PASSOU** indica critério verificado. **FALHOU** indica que a evidência contrariou o critério. **NÃO TESTADO** indica cobertura futura ou teste fora do escopo de leitura. **BLOQUEADO** indica que falta um artefato ou pré-requisito para executar o teste.

## Inventário e versões

- A raiz contém `.gitignore`, `AGENTS.md`, `ROADMAP.md`, o Compose em `ministack/` e a configuração, o lockfile e os artefatos locais em `terraform/`. `find app kubernetes argocd monitoring -type f` não retornou arquivos. A auditoria encontrou a branch `main` sem commits, índice vazio e nenhum remoto configurado.
- Presentes no WSL: Git, Terraform 1.17.2, AWS CLI 2.42.3, Docker 29.10.1, Compose 5.8.0 e Python 3.12.3. O lockfile fixa o provider AWS em 6.74.0. O Python do WSL e o Python embarcado na AWS CLI são ambientes distintos.
- Ausentes do PATH: pip, pip3, pytest, kubectl, kind, k3d, minikube, Helm, GitLab Runner, Argo CD, Nginx, Prometheus, Grafana, Loki e Trivy. O Python do WSL também não encontrou os módulos pip e pytest. Para componentes planejados como contêineres, a ausência de binário no host serve apenas como inventário.
- Ainda faltam README de operação, API, Dockerfile da aplicação, suíte de testes, manifests, chart, pipeline, configuração GitOps, observabilidade e runbooks.

## Resultados executados

| Componente | Status | Comando e finalidade | Resultado observado e critério de aceite |
| --- | --- | --- | --- |
| Estrutura e documentação inicial | PASSOU | `git status --short --branch --untracked-files=all`; inventário de arquivos e leitura de `AGENTS.md` e `ROADMAP.md`. | Regras e sequência de implementação presentes. README de operação e runbooks permanecem pendentes. |
| Sintaxe Terraform | PASSOU | `terraform -chdir=terraform fmt -check -recursive` e `terraform -chdir=terraform validate -no-color` verificam formatação e estrutura com o provider instalado. | Ambos saíram com código 0. A validação não consulta o S3 nem verifica drift. |
| Compose | PASSOU | `docker compose -f ministack/docker-compose.yml config --quiet` valida o modelo Compose. | Código 0. A imagem ainda usa `latest`; a publicação é em `127.0.0.1:4566`. |
| Docker e rota WSL → MiniStack | PASSOU | `docker ps` e `aws_local list-buckets --query 'Buckets[].Name'`. | Contêiner `8b4897c56ebf` saudável. A API respondeu com sucesso com a lista vazia. O critério deste teste é resposta no endpoint local. |
| Buckets e versionamento | FALHOU | `terraform -chdir=terraform state list`, `aws_local head-bucket --bucket lab-bucket` e `aws_local get-bucket-versioning --bucket devops-lab-relatorios`. | State lista `aws_s3_bucket.relatorios` e `aws_s3_bucket_versioning.relatorios`. A consulta ao bucket manual retornou 404 e a consulta de versionamento retornou `NoSuchBucket`. Aceite exige os dois buckets visíveis e `Status: Enabled` no gerenciado. |
| Persistência do MiniStack | FALHOU | Evidência histórica da baseline em `ROADMAP.md`: criação e leitura de bucket antes e depois de reiniciar instância descartável. | Bucket desapareceu após reinício no teste anterior. Esta auditoria não reiniciou contêineres. O principal reportou `StartedAt=2026-11-26T19:02:01.88991952Z` e `RestartCount=0`, insuficientes para determinar a causa da divergência. |
| Endpoints e credenciais AWS | PASSOU | Revisão estática de `terraform/provider.tf` e chamadas com ambiente isolado. | Credenciais fictícias e loopback para S3, EC2, IAM, STS e SQS. S3 usa path-style. DynamoDB exige endpoint explícito antes de entrar no escopo. |
| Proteção no Git | PASSOU | `git ls-files`, `git remote` e `git check-ignore -v` para artefatos reais e caminhos de exemplo. | Índice e remotos vazios. State, backup, dois planos, `.env`, `.aws/credentials` e `.kube/config` ignorados. Lockfile elegível. Os nomes `local.plan` e `kubeconfig.yaml` ficariam elegíveis, portanto padronizar nomes e localização antes de usá-los. |
| Permissões de arquivos sensíveis | FALHOU | `stat -c '%a %n' terraform/terraform.tfstate terraform/terraform.tfstate.backup terraform/deploy.tfplan terraform/versionamento.tfplan`. | Os quatro arquivos retornaram `644`. Critério proposto é `600` para artefatos privados do usuário no WSL, com backup fora do repositório em diretório privado. |
| Varredura inicial de segredos | PASSOU | Busca por formatos de chaves AWS `AKIA`/`ASIA` e cabeçalhos de chaves privadas nos arquivos fonte atuais, excluindo state, planos, cache Terraform e Git. | Nenhuma correspondência nesses formatos. A busca inicial tem cobertura limitada. |

Reproduza as consultas S3 no Bash do WSL. A função isola a configuração, mantém credenciais fictícias e força o endpoint local.

```bash
aws_local() {
  env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/nonexistent \
    AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test \
    AWS_EC2_METADATA_DISABLED=true NO_PROXY=127.0.0.1 \
    aws --no-cli-pager --cli-connect-timeout 3 --cli-read-timeout 5 \
    --region us-east-1 --endpoint-url http://127.0.0.1:4566 s3api "$@"
}
aws_local list-buckets --query 'Buckets[].Name'
aws_local head-bucket --bucket lab-bucket
aws_local get-bucket-versioning --bucket devops-lab-relatorios
```

## Testes planejados e critérios de aceite

Os comandos usam caminhos e nomes indicativos para componentes futuros. Ajuste-os à implementação aprovada. Rode testes que escrevem em um ambiente descartável autorizado e use somente credenciais fictícias e endpoints locais para chamadas AWS.

| Componente | Status inicial | Comandos e finalidade | Critério de aceite |
| --- | --- | --- | --- |
| Migração Terraform S3 | BLOQUEADO | Depois de recuperar a baseline e implementar os blocos de movimentação, rodar `terraform -chdir=terraform plan -no-color -detailed-exitcode` com a configuração local revisada. | Ambos os endereços movidos, com zero criação, alteração ou destruição. Revisar a saída mesmo quando houver código 2. |
| IAM, SQS, DynamoDB, VPC e EC2 | NÃO TESTADO | Validar módulos com `terraform -chdir=terraform validate`. Após provisionamento autorizado, consultar no endpoint local com `iam list-roles`, `sqs list-queues`, `dynamodb list-tables`, `ec2 describe-vpcs` e `ec2 describe-instances`, precedidos por AWS CLI isolada conforme a função acima, trocando o serviço. | Recursos previstos aparecem e cada operação requerida pelo projeto tem evidência. Registrar suporte parcial por operação. |
| API FastAPI e testes automatizados | BLOQUEADO | `python -m pytest -q app/tests`; `curl -fsS http://127.0.0.1:8080/health/live` e consulta equivalente para `/health/ready`. | Testes unitários e integração passam. Criar, listar e ler relatório de teste funciona. Entrada inválida é rejeitada. Readiness falha se o S3 cair e liveness continua passando. Endpoint AWS externo é recusado na configuração. |
| Dockerfile e Trivy | BLOQUEADO | `docker build -t relatorios:local app`, `docker image inspect --format '{{.Config.User}}' relatorios:local` e `trivy image --severity HIGH,CRITICAL --exit-code 1 relatorios:local` com base de vulnerabilidades disponível. | Build reproduzível com versões fixadas, usuário efetivo sem privilégios e scan aprovado pela política do pipeline. |
| Kubernetes e Nginx | BLOQUEADO | `kubectl --context kind-devops-lab apply --dry-run=client -f kubernetes/manifests/` após conferir o contexto; `kubectl --context kind-devops-lab rollout status deployment/relatorios -n lab`; requisitar health e relatórios pelo Nginx. | Manifests aceitos, rollout saudável, probes e limites presentes e tráfego HTTP chega à API. |
| Helm | BLOQUEADO | `helm lint kubernetes/charts/relatorios` e `helm template relatorios kubernetes/charts/relatorios`. | Lint e renderização passam com valores padrão e do laboratório, com imagens, portas, probes e recursos coerentes. |
| Aplicação → Kubernetes → MiniStack | BLOQUEADO | Em um pod de diagnóstico existente, usar `kubectl --context kind-devops-lab exec -n lab diag -- curl -fsS http://ministack:4566/_localstack/health` se esse caminho estiver disponível na imagem fixada. Confirmar com uma consulta S3 autenticada no endpoint privado configurado e com o fluxo de relatório pela API. | DNS e conexão funcionam no pod, e o fluxo confirma acesso ao bucket esperado. O loopback do pod aponta para o próprio pod. Planejar uma rota privada para o MiniStack mantendo a porta do host restrita ao loopback. |
| GitLab CI | BLOQUEADO | Validar `.gitlab-ci.yml` no CI Lint da instância GitLab autorizada, com `glab ci lint` se disponível. Exercitar teste, build e scan antes de habilitar a publicação. | Pipeline válido. Falha de teste ou scan impede publicação. Após aprovação separada, publicação produz digest verificável. |
| Argo CD | BLOQUEADO | `argocd app get relatorios` e `argocd app wait relatorios --sync --health --timeout 120` com aplicação e fonte Git autorizadas. | Revisão e digest esperados implantados, aplicação Synced e Healthy. Reversão de commit em ambiente aprovado restaura a versão registrada. |
| Prometheus, Grafana e Loki | BLOQUEADO | Consultar `/metrics` da API e `/api/v1/targets` do Prometheus via portas locais. Conferir painel Grafana e recuperar logs no Explore do Loki após requisição controlada. | Alvo ativo, painel mostra volume, erro e latência, logs identificam a requisição e a falha controlada dispara e resolve o alerta. |
| Recuperação e runbooks | NÃO TESTADO | Com um ambiente descartável aprovado, repetir teste de reinício após configurar armazenamento persistente e executar o runbook de recuperação. | Bucket, versionamento e objeto de teste sobrevivem ao reinício e à recriação controlada. Postmortem contém horários, impacto, evidências e ações. |

## Capacidade e compatibilidade

- **PASSOU para a baseline atual.** `free -h` reportou 15 GiB de RAM, 14 GiB disponíveis e 4 GiB de swap sem uso. `nproc` retornou 8. `df -h .` reportou 953 GiB aparentes livres no volume Linux. A capacidade real de crescimento do disco virtual também depende do espaço livre no Windows, ainda não medido.
- `docker stats --no-stream ministack` capturou 44,21 MiB de RAM, 12,29% de CPU e quatro processos. Uma única amostra descreve aquele momento e não dimensiona carga de pico.
- **NÃO TESTADO para a pilha completa.** Orçamento inicial estimado de 2–4 GiB para nó local, API e Nginx, mais 1–2 GiB para Argo CD e 2–4 GiB para observabilidade com retenção curta. São estimativas de trabalho. Builds, cache, imagens e volume de logs acrescentam picos que precisam ser medidos. Subir em etapas e repetir `free -h`, `docker stats --no-stream`, `df -h .` e `kubectl top pods -A` quando houver Metrics Server. Aceite proposto exige ausência de OOM e pressão de disco, swap sem crescimento sustentado e pelo menos 25% da RAM do WSL disponível durante a demonstração.
- Terraform e provider são compatíveis para validação local com as versões instaladas. Compatibilidade funcional de serviços AWS, versões do Python da aplicação, versões Kubernetes/Helm/Argo CD e ingestão Prometheus/Loki permanecem por verificar com uma matriz de versões fixadas e os testes acima.

## Correções propostas para revisão

1. Investigar a divergência dos buckets com logs e inspeção de armazenamento, mantendo o contêiner principal em execução. Estabelecer uma estratégia de persistência em instância descartável e identificar se há dados recuperáveis. Restaurar ou recriar recursos somente após revisão e aprovação dos efeitos sobre o state e os dados.
2. Restringir state, backup e planos a `600`, usar diretório externo com permissão `700` para cópias protegidas e padronizar planos como `*.tfplan`. Manter kubeconfigs locais sob `.kube/`. Rodar novamente `stat` e `git check-ignore -v`.
3. Fixar a imagem MiniStack por digest junto da mudança de persistência validada. Revisar a configuração antes de qualquer recriação. Confirmar suporte ao armazenamento persistente na imagem escolhida.
4. Definir o caminho de rede privado do cluster para o MiniStack e incluir teste negativo de fallback a endpoints públicos. Definir dependências fixadas quando cada componente for implementado e documentar os pré-requisitos no README.
5. Implementar a suíte da API antes de depender do pipeline para homologação. Consolidar runbooks e política de scan quando seus componentes entrarem no fluxo.

A homologação da baseline exige corrigir a divergência S3, comprovar persistência em ambiente isolado e restringir permissões. As verificações que alteram infraestrutura, removem recursos ou publicam remotamente ficam condicionadas à aprovação.
