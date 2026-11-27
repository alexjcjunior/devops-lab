# GitLab CI/CD e Trivy

A validação desta fase é local. O projeto GitLab, o Runner e o Container Registry devem ser configurados depois que houver aprovação para publicação remota.

## Arquitetura

```mermaid
flowchart LR
  V["validate · Terraform, Helm e segredos"] --> U["test · pytest unitário"]
  V --> I["test · MiniStack descartável"]
  U --> B["build · API e worker por SHA"]
  I --> B
  B --> S["security · Trivy, policy gate, SBOM"]
  S --> P["publish · manual na branch padrão protegida"]
  B --> P
  P --> D["GitLab Registry · referências por digest"]
```

O workflow executa em push de branches e em MRs da mesma origem. Quando há MR aberto, o push da branch de trabalho é suprimido para evitar duplicação. O GitLab deve rotear jobs para ambientes confiáveis conforme a origem. Um teste falho impede os builds via dependências obrigatórias. O job de publicação depende do sucesso de security, além dos artefatos de ambos os builds.

Cada build gera um arquivo Docker comprimido com checksum, identificado por `CI_COMMIT_SHA` e label OCI de revisão. A validação local, sem commit obrigatório, usa um fingerprint do contexto de build com prefixo `local-`. O scanner lê os arquivos sem acesso ao daemon. A etapa manual usa Skopeo para copiar os mesmos arquivos já escaneados. O checksum é revalidado antes da cópia. O digest do manifesto no registry é confirmado e registrado como `<repo>/<componente>@sha256:...` para uso futuro pelo ArgoCD. Hash do arquivo de transporte e digest da imagem no registry têm funções diferentes.

## Runner e variáveis

- Jobs normais usam a tag `lab-ci-ephemeral`. Provisione VMs descartáveis exclusivas para o projeto, Linux amd64, com Bash, Git, Python 3, Terraform, Helm, Trivy v0.76.0, Docker Engine, Compose e AWS CLI. Preserve equilíbrio de CPU, RAM e disco dos builds. Use Docker rootless quando suportado e valide o cenário neste mesmo tipo de VM antes de homologar. A execução local usou o Docker Engine do WSL.
- O executor shell, se adotado, deve operar apenas em VMs descartáveis sem outros projetos, credenciais pessoais, mounts do host ou acesso ao laboratório permanente. O acesso a um daemon rootful dá controle amplo sobre a VM. Não monte `/var/run/docker.sock` do host em uma imagem de job compartilhada e não ative `privileged` para DinD em runner compartilhado. Separe runners de execução confiável e de código de contribuição. Mantenha os recursos fixos do teste em uma VM por job, pois o fixture usa portas 14570 e 18080.
- O runner `lab-ci-publish` requer Bash, Git, gzip, sha256sum e Skopeo. Habilite-o como protegido e exclusivo do projeto. Ele não precisa de acesso ao Docker. Proteja a branch padrão e restrinja quem pode executar o job manual. Proteja o ambiente `registry` se o plano GitLab suportar.
- Defina `ENABLE_REGISTRY_PUBLISH=true` como variável protegida visível para a avaliação de regras. Defina `REGISTRY_PUSH_USER` e `REGISTRY_PUSH_TOKEN` protegidas, com escopo do ambiente `registry`, e aplique mascaramento ou ocultação onde disponível. Use token limitado ao registry do projeto, com leitura e escrita, vencimento e rotação. Não habilite depuração com variáveis reais. GitLab fornece `CI_REGISTRY` e `CI_REGISTRY_IMAGE`.
- Depois de configurar o projeto, use GitLab CI Lint e teste regras de branch, MR e default branch no servidor. Execute com publicação ainda desativada. Habilite-a somente após autorização. O job local recusa a publicação desde o início quando as condições GitLab não estão presentes.

[Segurança de runners](https://docs.gitlab.com/runner/security/) · [Sintaxe CI/CD](https://docs.gitlab.com/ci/yaml/) · [Variáveis](https://docs.gitlab.com/ci/variables/)

## Policy gate e exceções

Trivy v0.76.0 é instalado da release oficial imutável e verificado por SHA-256. Escaneia dependências Python no filesystem, as duas imagens, IaC e segredos. O job validate bloqueia segredos em arquivos visíveis ao Git antes do build. O job security bloqueia segredos em imagens. Relatórios de segredos contêm somente caminho, regra, severidade e linhas. O resultado bruto fica em diretório temporário privado. A saída IaC remove o trecho de código. O SBOM CycloneDX lista os componentes de cada imagem e a falta de um SBOM válido bloqueia o gate.

A política bloqueia **HIGH**, **CRITICAL** e todo achado de segredo. Vulnerabilidades sem correção continuam no critério. Falhas do scanner e relatórios inválidos também bloqueiam. `ci/security-exceptions.json` inicia vazio. Para aceitar um risco temporário, adicione entrada exata com `report`, `target`, `id`, `owner`, `reason`, `ticket` e `expires_on` em `YYYY-MM-DD`. O prazo inclui a data de expiração em UTC. Segredos não têm exceção. A alteração deve ser revisada junto do risco e da correção proposta. Restrinja mudanças de pipeline e política na branch protegida para que o código em revisão não possa enfraquecer o gate da publicação.

O cache do provider é segregado pelos lockfiles. O Trivy usa cache vinculado à versão e atualiza a base normalmente. Cache acelera execução. JUnit, JSON, SBOM e os arquivos Docker são artefatos explícitos com prazo de retenção. Terraform state, planos, kubeconfigs e segredos ficam fora dos artefatos. O build usa contexto Docker por lista de inclusão. A etapa validate recusa arquivos sensíveis sob controle do Git, mesmo quando adicionados forçadamente.

[Release Trivy](https://github.com/aquasecurity/trivy/releases/tag/v0.76.0) · [Scan de arquivos de imagem e CycloneDX](https://trivy.dev/docs/latest/guide/references/configuration/cli/trivy_image/)

## Execução local

```bash
make trivy-install
make ci-validate
make ci-unit
make ci-integration
make ci-build
make ci-security
```

`make ci-local` encadeia as etapas e para no primeiro erro. A validação estrutural offline requer PyYAML. Em WSL sem GNU Make no PATH, execute os subcomandos de `bash scripts/ci.sh` na mesma ordem, conforme o Makefile. Consulte [evidências](TEST_RESULTS.md) e o [runbook](runbooks/pipeline-troubleshooting.md).

**Exercício:** explique por que o SHA de commit vincula uma imagem ao código e por que um deploy deve identificar o manifesto pelo digest. Compare o que é reutilizado de cache com o que é auditado como artefato.
