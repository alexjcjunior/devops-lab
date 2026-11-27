# Diagnóstico do pipeline GitLab CI/CD

## Validação e testes

- Para erro de sintaxe, rode `python3 scripts/check-ci.py` e valide no CI Lint do GitLab antes de habilitar o pipeline remoto.
- Para falha Terraform, confira lockfiles, rede para o Terraform Registry e cache. Use `make ci-validate`. Esta etapa usa formatação, init e validate.
- Se o build não iniciar, confira os relatórios JUnit de unit e integration. Rode `make ci-unit` e `make ci-integration`. O fixture usa MiniStack por digest, portas 14570/18080 e recursos separados. Use `docker ps -a` e `docker logs` com o nome exato do fixture. Mantenha os contêineres e volumes originais do laboratório.
- Se tests não produzir JUnit, confira a escrita em `ci-out/junit` pelo UID 10001 do contêiner e o tmpfs usado pelo pytest.

## Segurança e artefatos

```bash
make ci-build
make ci-security
python3 scripts/ci-security.py enforce ci-out/security
```

Diferencie uma falha de execução do scanner de um achado bloqueador. Para erro de banco ou checks, confira acesso aos registries oficiais, versão e horário do Runner. Para um HIGH/CRITICAL, use ID, alvo, pacote e versão corrigida no JSON para planejar a correção. Uma exceção exige registro temporário com responsável, justificativa e chamado. Para segredo, trate a origem e rotacione o valor se for real. Consulte apenas a versão redigida do relatório.

Se um checksum não conferir no job security ou publish, descarte a tentativa e reconstrua a partir do commit aprovado. Confirme que os arquivos API e worker vieram dos dois jobs de build do mesmo pipeline.

## Publicação

Se o job não aparecer, confira origem push, branch padrão protegida e `ENABLE_REGISTRY_PUBLISH`. Se estiver bloqueado, confira o resultado do gate de segurança. Se Skopeo falhar, revise autorização do token, registry de destino e validade das credenciais. Evite imprimir o conteúdo do authfile. Uma falha entre os dois envios pode deixar uma imagem já publicada. Compare o digest remoto antes de repetir. A referência consumível é o digest verificado registrado em `images-by-digest.txt`.

O pipeline remoto precisa de CI Lint, runners provisionados e execução de homologação no GitLab. Os resultados locais não substituem essa etapa.
