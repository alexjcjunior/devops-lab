# Kubernetes e Helm no laboratório

O cluster Kind `devops-lab` tem um nó control-plane. API, worker e proxy Nginx rodam em Deployments separados no namespace `reports`. O Helm Chart instala uma réplica de cada por padrão. O Compose da aplicação continua disponível na porta 8080.

## Versões e pré-requisitos

| Componente | Versão |
| --- | --- |
| Kind | v0.30.0 |
| Kubernetes e kubectl | v1.34.0 |
| Helm | v3.19.0 |
| Nginx unprivileged | 1.28.0-alpine, origem fixada por digest |
| Imagens locais | `reports-api:1.0.0-kind.1`, `reports-worker:1.0.0-kind.1`, `reports-nginx:1.28.0-kind.1` |

A imagem do nó é a publicada pelo Kind v0.30.0 para Kubernetes v1.34.0. O kubectl tem a mesma versão do servidor, dentro da política oficial de skew. Helm 3.19 aceita Kubernetes 1.31 a 1.34. O Nginx unprivileged funciona como proxy HTTP simples em porta alta, sem API própria de Ingress, CRDs ou permissões no cluster. [Release Kind](https://github.com/kubernetes-sigs/kind/releases/tag/v0.30.0) · [Skew Kubernetes](https://kubernetes.io/releases/version-skew-policy/) · [Compatibilidade Helm](https://v3.helm.sh/docs/v3/topics/version_skew/) · [Nginx unprivileged](https://github.com/nginx/docker-nginx-unprivileged)

O script de instalação suporta WSL Linux amd64, verifica SHA-256 de kubectl, Kind e Helm, e grava em `~/.local/bin`. Use Docker Engine em execução e a infraestrutura Terraform aplicada. A porta 18081 deve estar livre. O cluster guarda credenciais no kubeconfig privado `~/.kube/devops-lab-kind`.

## Rede e configuração

```mermaid
flowchart LR
    Host["WSL · 127.0.0.1:18081"] --> Port["Kind · NodePort 30080"]
    subgraph NS["Namespace reports"]
        Port --> N["Nginx unprivileged"]
        N --> S["Service reports-api"]
        S --> A["Deployment API"]
        W["Deployment worker"] --> M["Service ministack · 4566"]
        A --> M
        M --> E["EndpointSlice IPv4"]
    end
    E --> D["Rede Docker privada do MiniStack"]
    D --> B["MiniStack · S3, SQS, DynamoDB"]
    C["Compose alternativo · 127.0.0.1:8080"] -.-> D
```

O nó Kind é conectado à rede Docker existente. O Service sem seletor resolve para um EndpointSlice com o IP privado atual do MiniStack. O deploy lê e valida o endereço antes de renderizar o chart. Se o contêiner MiniStack for recriado e receber outro IP, repita o deploy para atualizar o EndpointSlice. A porta Docker do MiniStack permanece publicada somente em `127.0.0.1:4566`. O EndpointSlice pertence ao namespace e usa um endereço alcançável apenas pela rede local. Não há isolamento de rede por pod neste laboratório.

O ConfigMap informa endpoint e nomes dos recursos. O Secret gerado pelo script contém somente o par fictício permitido pelo backend. O namespace exige Pod Security `restricted`. Os containers executam sem root, sem token de ServiceAccount, sem escalada de privilégios e com filesystem raiz somente leitura. O Nginx usa `emptyDir` para seu PID e arquivos temporários. A API tem probes de startup, liveness e readiness. O worker não expõe listener. O kubelet supervisiona seu processo principal e a conectividade do worker é verificada pelo teste funcional.

## Reproduzir

```bash
make k8s-install
make k8s-cluster
make k8s-images
make k8s-validate
make k8s-deploy
make k8s-diagnose
make k8s-test
```

Sem GNU Make no PATH, use `bash scripts/install-kubernetes-tools.sh` e os comandos `bash scripts/kubernetes.sh cluster`, `images`, `validate`, `deploy` e `diagnose`. O ensaio é `bash scripts/test-kubernetes.sh`. A instalação de imagens usa plataforma única amd64 e `imagePullPolicy: Never`. Ao alterar código ou dependências, incremente a tag nos valores e no script de build para disparar um novo rollout.

A URL é `http://127.0.0.1:18081`. Confira `/docs`, `/health/live`, `/health/ready` ou as rotas de [relatórios](reports-api.md). Os exemplos do README usam a porta 8080 no Compose. Troque pela 18081 para o Kind. Os dois ambientes compartilham a fila e os dados do laboratório. Para atribuir o processamento ao worker Kubernetes em testes, mantenha o worker Compose parado.

## Exercícios

1. Compare `kubectl get deployment`, ReplicaSet e pod e identifique qual controlador criou o substituto após a exclusão.
2. Explique por que readiness remove um pod dos endpoints e liveness pode reiniciá-lo. Compare a rota `/nginx-health` com `/health/ready`.
3. Renderize o chart com duas réplicas da API e confira como as requests totais mudam. Restaure o valor padrão após o exercício.
4. Localize o IP privado do MiniStack no EndpointSlice e explique o efeito de um IP desatualizado no readiness.

[Runbook de diagnóstico](runbooks/kubernetes-troubleshooting.md) · [Evidências](TEST_RESULTS.md)
