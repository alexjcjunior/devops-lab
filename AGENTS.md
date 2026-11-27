# Instruções do projeto

## Escopo e fluxo de trabalho

- Este é o laboratório local de portfólio `devops-cloud-gitops-lab`, desenvolvido no WSL2 Ubuntu 24.04 em Windows 11 com 32 GB de RAM. Use o `ROADMAP.md` para identificar a etapa aprovada.
- Inspecione arquivos e mudanças existentes antes de editar. Preserve o trabalho do responsável. Faça apenas as alterações necessárias para a etapa aprovada e aguarde aprovação antes de iniciar outra.
- Atue como mentor. Explique a função dos arquivos, os comandos necessários, decisões, riscos e alternativas relevantes. Encerre a etapa com resultados reais, critérios de aceite, pendências e um desafio prático.

## Terraform e MiniStack

- Execute comandos do projeto no WSL quando dependerem das ferramentas do laboratório. Verifique o diretório, a configuração do provider e os endpoints antes de usar AWS CLI, Terraform ou SDK.
- Para chamadas AWS, use somente o MiniStack e credenciais fictícias. No host, use `http://127.0.0.1:4566`. Em contêineres e pods, use um endereço privado do laboratório configurado explicitamente para o emulador. Bloqueie fallback para endpoints AWS reais e descoberta de credenciais reais.
- Preserve `devops-lab-relatorios`, seu versionamento e o state existente. Trate `lab-bucket` como gerenciado manualmente. Revise endereços e plano antes de mover recursos para módulos. Registre o suporte observado de cada serviço e operação.
- Solicite aprovação explícita antes de `terraform apply`, ações destrutivas e publicação remota. Provisionamento na AWS real está fora deste laboratório. Considere destrutivas ações que removam dados ou possam perder o armazenamento do emulador, incluindo remover volumes ou recriar o contêiner sem persistência comprovada.
- Preserve state, backups e planos fora do Git e de artefatos de CI. Guarde backups protegidos antes de migrações aprovadas. Evite imprimir conteúdo de state, planos ou valores sensíveis. Mantenha o lockfile Terraform versionado e revise mudanças de versão intencionais.

## Implementação e verificação

- Fixe versões de ferramentas, dependências e imagens sempre que possível. Prefira digests para imagens publicadas. Mantenha credenciais reais fora dos arquivos, logs e histórico do Git. Use variáveis protegidas para credenciais autorizadas de CI.
- Valide cada componente por seu fluxo normal. Registre comando, contexto, resultado observado e lacunas de verificação. Identifique explicitamente testes não executados e não invente evidência.
- Configure o ambiente em etapas. Comece com um nó, uma réplica por serviço quando adequado, limites de CPU e memória e retenção curta de telemetria. Meça o consumo no WSL antes de adicionar capacidade.
- Use cenários reversíveis e recursos descartáveis para testes e incidentes. Documente como detectar, diagnosticar e recuperar a falha antes de realizar uma simulação aprovada.
