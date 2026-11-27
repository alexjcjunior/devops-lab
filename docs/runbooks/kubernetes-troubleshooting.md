# Diagnóstico Kubernetes no Kind

Use o kubeconfig dedicado para garantir que os comandos atinjam apenas o laboratório.

```bash
export PATH="$HOME/.local/bin:$PATH"
export KUBECONFIG="$HOME/.kube/devops-lab-kind"
kubectl --context kind-devops-lab get nodes
kubectl --context kind-devops-lab -n reports get deployment,pods,svc,endpointslice -o wide
kubectl --context kind-devops-lab -n reports get events --sort-by=.metadata.creationTimestamp
```

## Imagem ou rollout indisponível

Use `kubectl --context kind-devops-lab -n reports describe pod <nome>` e `kubectl --context kind-devops-lab -n reports logs <nome> --previous`. Para `ErrImageNeverPull`, confirme a tag no chart e rode `make k8s-images`. Se o containerd reportar digest OCI ausente, reexporte as imagens pelo alvo de plataforma única. Para validar mudanças, rode `make k8s-validate` antes de `make k8s-deploy`. Confira a revisão com `helm --kube-context kind-devops-lab -n reports history reports`.

## HTTP local ou dependências indisponíveis

```bash
curl -fsS http://127.0.0.1:18081/nginx-health
curl -fsS http://127.0.0.1:18081/health/ready
docker port devops-lab-control-plane
docker port ministack 4566/tcp
kubectl --context kind-devops-lab -n reports exec deploy/reports-api -- \
  python -c 'from reports.backend import Backend; Backend().ready()'
kubectl --context kind-devops-lab -n reports logs deploy/reports-worker --tail=30
```

Se o proxy responder e readiness falhar, confira `ministack-docker`, a presença do nó na rede do MiniStack e a saúde do emulador. Rode `make k8s-cluster` para restabelecer a conexão do nó, caso ausente, e `make k8s-deploy` para atualizar o IP. Evite recriar MiniStack ou alterar volumes durante diagnóstico. A comparação com a AWS CLI deve usar credenciais fictícias e o endpoint local conforme o [runbook MiniStack](ministack-recovery.md).

## Capacidade e recuperação de pod

```bash
kubectl --context kind-devops-lab get --raw \
  /api/v1/nodes/devops-lab-control-plane/proxy/stats/summary
docker stats --no-stream devops-lab-control-plane
```

Compare `cpu.usageNanoCores` e `memory.workingSetBytes` por container com os limites do chart. `usageNanoCores` dividido por 1.000.000 resulta em millicores. Processos recém-iniciados podem ainda não ter uma amostra de CPU. A medição pontual mede o consumo naquele instante. O ensaio `make k8s-test` exclui um pod de API, aguarda seu substituto, escala temporariamente para dois e retorna para uma réplica. Use-o somente quando uma interrupção breve no laboratório for aceitável.

Para retornar ao Compose com o mesmo backend, escale API e worker Kubernetes a zero, espere os pods terminarem e rode `make app-build app-up`. Para voltar ao Kind, pare o Compose com `make app-stop` e reconcilie o chart com `make k8s-deploy`. O processo não requer remover o cluster, volumes ou containers MiniStack.
