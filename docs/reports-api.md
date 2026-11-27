# API de relatórios assíncronos

Base HTTP local `http://127.0.0.1:8080`. Swagger em `/docs` e OpenAPI em `/openapi.json`.

| Método e rota | Contrato |
| --- | --- |
| `GET /health/live` | 200 enquanto o processo HTTP está ativo. |
| `GET /health/ready` | 200 quando bucket, fila e tabela respondem. Em caso de falha retorna 503. |
| `GET /metrics` | Métricas Prometheus de contagem e duração HTTP. Labels usam rotas parametrizadas. |
| `POST /reports?filename=relatorio.csv` | Recebe bytes no corpo e retorna 202 e os metadados. Aceita `Idempotency-Key` UUID para reenvio. |
| `GET /reports?limit=25&after=...` | Retorna `items` e `next`. Passe `next` como `after` até receber `null`. O limite é por página lida no DynamoDB e uma página pode conter menos itens. |
| `GET /reports/{report_id}` | Metadados, tentativas, SHA-256 e status `uploading`, `queued`, `processing`, `complete` ou `failed`. |
| `GET /reports/{report_id}/download` | Retorna os bytes da versão registrada como anexo. |

O upload aceita corpo binário bruto de até 10 MiB, inclusive quando recebido em chunks. Nomes têm até 120 caracteres ASCII e aceitam letras, números, ponto, sublinhado e hífen. O servidor usa o UUID como chave de armazenamento. Respostas usuais incluem 400 para corpo vazio, 408 para timeout de leitura, 413 para tamanho, 422 para entrada inválida, 404 para ID inexistente, 409 para conflito de idempotência ou upload pendente e 503 para dependência indisponível. Um 503 no upload inclui o ID para repetir a mesma solicitação.

## Comportamento de falha

A API reserva o UUID com escrita condicional no DynamoDB, grava a versão no S3 e publica a tarefa. Não há transação distribuída entre os três serviços. Se o envio ao SQS falhar, reenvie o mesmo conteúdo, nome e chave de idempotência. A reserva e a versão são reaproveitadas. Falhas definitivas exigem análise dos logs e novo envio com outro UUID.

O worker usa tentativa limitada a três, lease com token e atualização condicional. Mensagens repetidas de relatórios já concluídos são confirmadas sem repetir o processamento. O processamento lê a versão registrada, verifica tamanho e SHA-256 e atualiza o status. A confirmação da mensagem ocorre após gravar o estado terminal. Falhas de dependência no loop têm espera limitada e o processo volta a sondar os serviços. Os clientes Boto3 têm timeouts e usam somente o endpoint local configurado.

## Ambiente e limites

- A API e o worker executam como UID/GID 10001, com filesystem raiz somente leitura, capabilities removidas e `no-new-privileges`. O Python é fixado por digest e os pacotes são fixados em `app/requirements*.txt`.
- O emulador usa conta fictícia e políticas IAM emuladas. A role criada pelo Terraform é usada para demonstrar configuração de infraestrutura. A API e o worker autenticam com chaves fictícias fixas. O ensaio não comprova least privilege nem assume role.
- A validação de indisponibilidade usa outro MiniStack e outros volumes. O runtime principal conserva os volumes e a rede do INC-001. A durabilidade após perda abrupta segue as limitações do postmortem.
- Métricas e logs da API estão disponíveis localmente. O worker registra eventos em JSON no stdout. O pipeline não pressupõe Kubernetes ou um coletor de métricas instalado.
