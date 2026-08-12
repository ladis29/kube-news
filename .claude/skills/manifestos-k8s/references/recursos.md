# Recursos: requests, limits e QoS

## Por que memória trava e CPU não

São recursos de naturezas diferentes, e é daí que sai toda a assimetria:

- **CPU é compressível.** Passar do `limit` gera *throttling* — o container recebe menos fatias
  de tempo e fica lento. Ninguém morre. Por isso o limit de CPU pode ter folga sobre o request:
  a folga é usada nos picos (boot, GC, requisição pesada) e devolvida depois.
- **Memória não é compressível.** Não existe "usar memória mais devagar". Passar do `limit` é
  OOMKill imediato — o kernel mata o processo (exit 137) no meio do que estava fazendo. Por
  isso **`limit == request` em memória**: se você não pode usar mais do que o limit sem morrer,
  reservar menos do que isso só cria a ilusão de caber mais pods no nó, até o dia em que não
  cabe.

```yaml
resources:
  requests:
    cpu: 100m        # o que o scheduler reserva
    memory: 256Mi
  limits:
    cpu: 500m        # folga: throttling atrasa, não mata
    memory: 256Mi    # igual ao request: OOMKill não perdoa
```

## Classes de QoS e ordem de despejo

O Kubernetes classifica o pod pelo que ele declarou, e usa isso para decidir quem morre quando
o nó fica sem memória:

| Classe | Como se obtém | Despejo |
|---|---|---|
| **Guaranteed** | `limits == requests` em CPU **e** memória, em todos os containers | Último a ser despejado |
| **Burstable** | Tem requests, mas limits diferem (o caso do padrão acima) | Despejado conforme o quanto passou do request |
| **BestEffort** | **Nenhum** request nem limit | **Primeiro a morrer, sempre** |

BestEffort é o que se ganha "de graça" ao esquecer `resources` — e é a pior posição possível na
fila. É por isso que a regra 1 não tem exceção.

O padrão do time (memória travada, CPU com folga) é Burstable de propósito: Guaranteed exigiria
travar a CPU também, o que estrangula o pico de boot em troca de uma posição na fila de despejo
que a memória travada já protege na prática.

## Pontos de partida por workload

Números para **começar**, sempre com comentário dizendo que serão calibrados. Nunca copie sem
medir depois.

| Workload | CPU request | CPU limit | Memória (request = limit) |
|---|---|---|---|
| Web Node/Express (esta app) | `100m` | `500m` | `256Mi` |
| Web Java/JVM | `250m` | `1000m` | `512Mi`–`1Gi` (heap + overhead) |
| PostgreSQL (lab/dev) | `100m` | `500m` | `512Mi` |
| Worker de fila | `100m` | `500m` | `256Mi` |
| initContainer (espera/migration curta) | `10m` | `50m` | `32Mi` |
| Sidecar (log/proxy) | `10m` | `100m` | `64Mi` |

Sobre a JVM: memória do container **não** é heap. Se `-Xmx` for igual ao limit do container, o
processo é OOMKilled pelo overhead de metaspace, threads e buffers nativos antes de o GC entrar
em ação. Deixe margem ou use `-XX:MaxRAMPercentage=75`.

## Calibrar com consumo real

```bash
kubectl top pod -n <ns> --containers          # instantâneo (precisa do metrics-server)
kubectl describe pod <pod> -n <ns>            # eventos: OOMKilled, evicted, Insufficient
```

Regra de ajuste: **request ≈ uso médio em regime**, **limit de memória ≈ pico observado com
margem**. Request muito acima do uso desperdiça nó inteiro (o scheduler reserva o que você
pediu, não o que você usa); request muito abaixo enche o nó de pods que não cabem no pico.

## Sintomas e o que significam

| Sintoma | Causa provável |
|---|---|
| `OOMKilled`, exit code 137 | Limit de memória baixo demais, ou vazamento. Meça antes de aumentar |
| Latência alta sem erro, CPU no teto | Throttling — limit de CPU apertado |
| Pod em `Pending`, evento `Insufficient cpu/memory` | Nenhum nó comporta o **request**. Reduza o request ou aumente o cluster |
| Pod `Evicted` sob pressão do nó | BestEffort ou muito acima do request. Declare/ajuste |
| `CrashLoopBackOff` logo após o start | Raramente é recurso — cheque logs e dependências primeiro |

## Redes de segurança do namespace

Não substituem declarar `resources` no manifesto, mas evitam que um esquecimento derrube o nó.

**LimitRange** — default e teto por container no namespace:

```yaml
apiVersion: v1
kind: LimitRange
metadata:
  name: defaults
  namespace: kube-news
spec:
  limits:
    - type: Container
      default:        { cpu: 500m, memory: 256Mi }   # vira limit se omitido
      defaultRequest: { cpu: 100m, memory: 256Mi }   # vira request se omitido
      max:            { cpu: "2",  memory: 2Gi }
```

Com um LimitRange, um pod sem `resources` deixa de ser BestEffort — mas passa a rodar com
números que ninguém escolheu para ele. Continue declarando.

**ResourceQuota** — teto agregado do namespace, útil quando o cluster é compartilhado:

```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: cota
  namespace: kube-news
spec:
  hard:
    requests.cpu: "4"
    requests.memory: 8Gi
    limits.cpu: "8"
    limits.memory: 16Gi
```

Com ResourceQuota ativo, **pod sem `resources` é rejeitado no apply** — o que é exatamente o
comportamento desejado.
