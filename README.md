# DevOps Cloud GitOps Lab

Laboratório de portfólio para provisionar, testar e operar uma aplicação de relatórios assíncrona no WSL2. A infraestrutura simula APIs AWS com MiniStack. Os serviços, a aplicação e as interfaces de operação são acessados localmente.

- **Infraestrutura:** Terraform provisiona um bucket S3 versionado, uma role IAM, uma fila SQS e uma tabela DynamoDB.
- **Aplicação:** FastAPI recebe arquivos. O worker Python consome a fila, verifica a versão armazenada e atualiza o status no DynamoDB.
- **Entrega:** Docker Compose para execução rápida. Kind, Helm, Nginx e Argo CD para deploy e reconciliação GitOps.
- **Qualidade e operação:** pytest, pipeline GitLab CI, Trivy, SBOM CycloneDX, Prometheus e Grafana.

## Arquitetura

```mermaid
flowchart LR
    User["Cliente local"] -->|"127.0.0.1:18081"| Nginx
    Git["Git interno · chart Helm"] --> Argo["Argo CD"]
    Argo --> API
    Argo --> Worker
    subgraph Kind["Kubernetes · Kind"]
        Nginx --> API["FastAPI"]
        Worker["Worker Python"]
        Prom["Prometheus"] -->|"Metricas HTTP"| API
        Prom -->|"CPU e memoria"| Kubelet["Kubelet / cAdvisor"]
        Graf["Grafana"] --> Prom
    end
    subgraph AWS["MiniStack · rede Docker privada"]
        S3["S3 versionado"]
        SQS["SQS Standard"]
        DDB["DynamoDB"]
    end
    API --> S3
    API -->|"Enfileira tarefa"| SQS
    SQS --> Worker
    Worker -->|"Valida versão e SHA-256"| S3
    API --> DDB
    Worker -->|"Atualiza status"| DDB
    TF["Terraform · duas raízes locais"] --> AWS
```

## Executar no WSL2

Pré-requisitos: Ubuntu no WSL2, Docker Engine, Docker Compose, GNU Make, Terraform e AWS CLI. Os comandos pressupõem a raiz do repositório.

### 1. Provisionar um laboratório novo

Se a infraestrutura já estiver em execução, vá para a etapa 2. Em uma instalação nova, crie os volumes externos e inicie o emulador.

```bash
docker volume create devops-lab-ministack-state
docker volume create devops-lab-ministack-s3
docker compose -f ministack/docker-compose.yml up -d --wait
make init
```

Planeje e revise as criações em cada raiz. Execute os comandos `apply` apenas no laboratório novo, após aprovar os planos. O provider está configurado para o loopback com credenciais fictícias.

```bash
tf_local() {
  env -i PATH="$PATH" HOME=/nonexistent CHECKPOINT_DISABLE=1 \
    AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_EC2_METADATA_DISABLED=true \
    AWS_ENDPOINT_URL=http://127.0.0.1:4566 NO_PROXY=127.0.0.1 terraform "$@"
}

umask 077
plans=$(mktemp -d "$HOME/devops-lab-plans.XXXXXXXX")
tf_local -chdir=terraform plan -out="$plans/s3.tfplan"
tf_local -chdir=terraform/services plan -out="$plans/services.tfplan"

# Após revisar e aprovar os dois planos
tf_local -chdir=terraform apply "$plans/s3.tfplan"
tf_local -chdir=terraform/services apply "$plans/services.tfplan"
make test
```

### 2. Escolher como executar a aplicação

| Opção | Comandos | API |
| --- | --- | --- |
| Docker Compose | `make app-build app-up` | `http://127.0.0.1:8080/docs` |
| Kubernetes local | `make k8s-install k8s-cluster k8s-images` e `make k8s-deploy` | `http://127.0.0.1:18081/docs` |

Use uma opção por vez nos ensaios, pois os workers compartilham a fila. Confirme `GET /health/ready` antes de enviar um relatório. [Guia Kubernetes e Helm](docs/kubernetes.md)

### 3. Enviar um relatório

```bash
base=http://127.0.0.1:18081  # Use 8080 no Compose
id=$(cat /proc/sys/kernel/random/uuid)
printf 'regiao,total\nlocal,2\n' | curl -fsS \
  -H "Idempotency-Key: $id" -H 'Content-Type: application/octet-stream' \
  --data-binary @- "$base/reports?filename=relatorio.csv"
curl -fsS "$base/reports/$id"  # Aguarde o status complete
curl -fsS "$base/reports/$id/download"
```

[Contrato da API](docs/reports-api.md)

## GitOps e monitoramento

Com a release Kubernetes `reports` pronta, execute:

```bash
bash scripts/gitops.sh install
bash scripts/gitops.sh sync
bash scripts/monitoring.sh
```

O Argo CD acompanha o chart por um Git interno somente leitura e corrige drift. A exclusão automática de recursos fica desabilitada. Abra cada interface com o comando correspondente em um terminal separado.

| Interface | Comando | Endereço |
| --- | --- | --- |
| Argo CD | `bash scripts/gitops.sh argocd-ui` | `https://127.0.0.1:18443` |
| Prometheus | `bash scripts/gitops.sh prometheus-ui` | `http://127.0.0.1:19090` |
| Dashboard Grafana | `bash scripts/gitops.sh grafana-ui` | `http://127.0.0.1:13000/d/devops-lab-reports` |

O Argo CD usa certificado local autoassinado. Para o primeiro login, consulte a senha inicial no seu terminal.

```bash
"$HOME/.local/bin/kubectl" --kubeconfig "$HOME/.kube/devops-lab-kind" \
  -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
```

## Testes e limitações

| Comando | Cobertura |
| --- | --- |
| `make app-test` | Testes unitários com pytest |
| `make app-integration` | Fluxo completo, duplicidade, retry e indisponibilidade em MiniStack isolado |
| `make k8s-test` | Recuperação de pod, escala temporária da API e upload concorrente |
| `make trivy-install` e `make ci-local` | Validação, testes, build, segurança e SBOM, sem publicação |

- **GitLab CI:** configuração e etapas equivalentes verificadas localmente. O CI Lint e a execução em Runner remoto ainda não foram validados. [Guia do pipeline](docs/gitlab-ci.md)
- **Trivy:** a última baseline registrou 301 ocorrências bloqueadoras HIGH ou CRITICAL, incluindo repetições entre relatórios. O gate de publicação permanece ativo e sem exceções. [SEC-001](docs/security/SEC-001.md)
- **Emulação:** MiniStack usa credenciais fictícias. IAM, durabilidade e criptografia têm limitações. Uma queda abrupta pode perder metadados recentes. [Runbook MiniStack](docs/runbooks/ministack-recovery.md)
- **Operação:** Kind com um nó, Argo CD sem alta disponibilidade, Git interno sem TLS e Grafana local somente para visualização. O histórico do Prometheus é temporário. O EndpointSlice do MiniStack é mantido pelo bootstrap. A API é uma demonstração local sem autenticação de clientes.

[Resultados de testes](docs/TEST_RESULTS.md) · [Roadmap](ROADMAP.md)
