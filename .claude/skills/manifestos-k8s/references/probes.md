# Probes

## As três probes

| | `startupProbe` | `livenessProbe` | `readinessProbe` |
|---|---|---|---|
| Pergunta | O boot terminou? | O processo travou? | Posso receber tráfego? |
| Roda quando | Só até passar uma vez | Depois da startup, para sempre | Depois da startup, para sempre |
| Falhar significa | Mata o container (esgotou a janela) | Mata o container | Sai dos endpoints do Service |
| Pode checar dependência | Se o boot depende dela | **Nunca** | Sim |
| Postura | Paciente | Tolerante | Agressiva |

Enquanto a `startupProbe` não passa, as outras duas **não rodam** — é exatamente para isso que
ela existe. Sem ela, o único jeito de cobrir boot lento seria inflar `initialDelaySeconds` da
liveness, que é um número chutado uma vez e que continua atrasando a detecção de travamento
para sempre.

## Por que liveness nunca toca em dependência externa

Liveness que consulta o banco transforma "banco lento por 30s" em "todos os pods da aplicação
são mortos ao mesmo tempo". O reinício não conserta o banco; e os pods reiniciando em massa
somam carga de reconexão bem quando o banco está pior. A regra prática: se a resposta da probe
pode mudar por causa de algo **fora** do container, ela não é liveness.

Readiness é o lugar certo para checar dependência — o pod sai do balanceador, o tráfego vai
para quem consegue atender, e ele volta sozinho na próxima sonda quando o banco melhorar.

## Calculando a janela de boot

A janela da `startupProbe` é `failureThreshold × periodSeconds`. Dimensione para o **pior**
boot observado com folga — estourar mata o container.

```yaml
startupProbe:
  httpGet: { path: /health, port: http }
  periodSeconds: 5
  failureThreshold: 30      # 5 × 30 = até 150s de boot
```

Período curto detecta o boot pronto rápido; o `failureThreshold` é quem dá a paciência. Prefira
`periodSeconds: 5` + threshold alto a `periodSeconds: 30` + threshold baixo — o primeiro põe o
pod no ar assim que ele estiver pronto.

Para liveness e readiness, a mesma multiplicação define o tempo até a ação:

```yaml
livenessProbe:            # 20 × 3 = ~60s até matar. Tolerante de propósito.
  periodSeconds: 20
  timeoutSeconds: 3
  failureThreshold: 3

readinessProbe:           # 5 × 2 = ~10s até sair do Service. Agressiva de propósito.
  periodSeconds: 5
  timeoutSeconds: 2
  failureThreshold: 2
```

`timeoutSeconds` menor que `periodSeconds`, sempre — senão as sondas se empilham.

## Receitas por workload

### Aplicação HTTP com endpoints próprios

O caso desta aplicação (`src/system-life.js`): `/health` responde só pelo processo, `/ready`
tem semântica própria de prontidão.

```yaml
startupProbe:
  httpGet: { path: /health, port: http }   # port pelo NOME da porta do container
  periodSeconds: 5
  failureThreshold: 30
livenessProbe:
  httpGet: { path: /health, port: http }
  periodSeconds: 20
  timeoutSeconds: 3
  failureThreshold: 3
readinessProbe:
  httpGet: { path: /ready, port: http }
  periodSeconds: 5
  timeoutSeconds: 2
  failureThreshold: 2
```

`port: http` referencia o nome declarado em `ports[].name` — mesmo motivo do `targetPort` por
nome no Service.

### Banco de dados (PostgreSQL)

As duas probes existem, mas perguntam coisas diferentes: uma pergunta se o postmaster aceita
conexão, a outra se dá para executar query no banco da aplicação com o usuário dela.

```yaml
startupProbe:                # cobre o initdb da primeira subida
  exec:
    command: ["pg_isready", "-h", "127.0.0.1", "-p", "5432"]
  periodSeconds: 5
  failureThreshold: 24
livenessProbe:               # só o processo — nada de query
  exec:
    command: ["pg_isready", "-h", "127.0.0.1", "-p", "5432"]
  periodSeconds: 20
  timeoutSeconds: 5
  failureThreshold: 3
readinessProbe:              # pergunta diferente: a query roda?
  exec:
    command:
      - sh
      - -c
      - psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c 'SELECT 1' > /dev/null
  periodSeconds: 5
  timeoutSeconds: 3
  failureThreshold: 2
```

`exec` custa um processo a cada sonda — não abuse do período.

### Worker sem porta

Sem HTTP não há `httpGet`, mas a distinção continua valendo:

```yaml
livenessProbe:               # o loop principal ainda bate o heartbeat?
  exec:
    command: ["sh", "-c", "test $(( $(date +%s) - $(stat -c %Y /tmp/heartbeat) )) -lt 60"]
  periodSeconds: 30
  failureThreshold: 3
readinessProbe:              # conectado no broker?
  exec:
    command: ["test", "-f", "/tmp/ready"]
  periodSeconds: 5
  failureThreshold: 2
```

Worker que não recebe tráfego de Service pode dispensar readiness — mas não a liveness, senão
um processo travado fica ocupando recurso indefinidamente sem processar nada.

### `tcpSocket` — o último recurso

Só prova que a porta aceita conexão, não que a aplicação responde. Use quando o processo não
expõe HTTP nem tem CLI de saúde, e sabendo da limitação.

## Anti-padrões

- **Readiness apontando para `/health`** — a probe deixa de significar "pronto para tráfego" e
  o pod entra no balanceador antes de conseguir atender. Se não existe endpoint de readiness,
  falta código na aplicação; sinalize isso em vez de reusar o `/health`.
- **Liveness consultando o banco** — descrito acima: transforma degradação em massacre.
- **`initialDelaySeconds` grande na liveness** — chute que fica no manifesto para sempre.
  Quase sempre o que se queria era `startupProbe`.
- **Só liveness, sem readiness** — o pod recebe tráfego durante o boot inteiro e devolve erro
  para o usuário, sem nenhum sintoma no `kubectl get pods`.
- **`startupProbe` onde o problema é o processo morrer** — probe nenhuma cobre container que já
  terminou. Dependência que precisa existir *antes* do processo iniciar é `initContainer`:

  ```yaml
  initContainers:
    - name: wait-postgres
      image: postgres:18-alpine
      command: ["sh", "-c", 'until pg_isready -h "$DB_HOST" -p "$DB_PORT"; do sleep 2; done']
      envFrom:
        - configMapRef: { name: kube-news-config }
      resources:                 # init disputa o mesmo nó: declare (regra 1)
        requests: { cpu: 10m, memory: 32Mi }
        limits:   { cpu: 50m, memory: 32Mi }
  ```

- **`failureThreshold: 1` na liveness** — um blip de rede ou uma pausa de GC mata o pod.
