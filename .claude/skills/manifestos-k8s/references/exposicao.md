# Exposição: Service, Ingress e anotações de cloud

## Árvore de decisão

Comece sempre por **"quem precisa alcançar isto?"**:

```
Quem consome?
├── Só pods do cluster ......................... ClusterIP
│   └── E precisa endereçar pod a pod
│       (StatefulSet, cluster de banco) ........ headless (clusterIP: None)
└── Alguém de fora do cluster
    ├── É HTTP/HTTPS e há (ou haverá) mais de
    │   um serviço exposto ..................... Ingress → ClusterIP
    ├── É o único serviço de borda, ou não é
    │   HTTP (TCP/UDP puro) .................... LoadBalancer
    └── Lab, acesso direto por nó .............. NodePort (exceção)
```

`ClusterIP` é o default e deve continuar sendo a resposta na maior parte das vezes. Cada
`LoadBalancer` provisiona um balanceador de verdade na cloud, com custo mensal fixo — a conta
cresce por Service, não por tráfego.

**Banco de dados é sempre `ClusterIP`.** Expor Postgres em LoadBalancer não é decisão de
arquitetura, é incidente de segurança.

## Anatomia correta

```yaml
apiVersion: v1
kind: Service
metadata:
  name: kube-news
  namespace: kube-news
  labels:
    app.kubernetes.io/name: kube-news
    app.kubernetes.io/instance: kube-news-dev
    app.kubernetes.io/component: web
    app.kubernetes.io/part-of: kube-news
    app.kubernetes.io/managed-by: kubectl
spec:
  type: ClusterIP
  selector:                        # SÓ o par imutável — igual ao selector do Deployment
    app.kubernetes.io/name: kube-news
    app.kubernetes.io/instance: kube-news-dev
  ports:
    - name: http
      port: 80                     # porta do Service
      targetPort: http             # NOME da porta do container, não número
      protocol: TCP
```

Dois pontos que quebram em silêncio, sem erro no apply:

- **`targetPort` por nome.** Se a porta do container mudar de 8080 para 3000, o nome `http`
  continua válido; o número 8080 vira um Service que aponta para o nada.
- **Selector com `version`.** Para de casar no próximo release e o Service fica sem endpoints.
  Use apenas `name` + `instance`, o mesmo par imutável do `selector.matchLabels`.

Diagnóstico rápido quando "o Service não responde":

```bash
kubectl get endpoints <svc> -n <ns>   # lista vazia = selector não casa com nenhum pod pronto
```

Lista vazia significa uma de duas coisas: o selector está errado, ou os pods não estão
`Ready` — a readiness é quem coloca o pod nos endpoints.

## Headless

Sem IP virtual e sem balanceamento: o DNS devolve os IPs dos pods diretamente. É o que
StatefulSet usa para dar nome estável a cada réplica
(`postgres-0.postgres.kube-news.svc.cluster.local`).

```yaml
spec:
  clusterIP: None
  selector: { app.kubernetes.io/name: postgres, app.kubernetes.io/instance: postgres-dev }
  ports:
    - name: postgres
      port: 5432
      targetPort: postgres
```

## LoadBalancer na AWS/EKS

Sem anotação, o cloud provider nativo do EKS provisiona um **Classic Load Balancer** — o tipo
legado. Declare o tipo explicitamente:

```yaml
metadata:
  annotations:
    service.beta.kubernetes.io/aws-load-balancer-type: "nlb"
    service.beta.kubernetes.io/aws-load-balancer-scheme: "internet-facing"  # ou internal
spec:
  type: LoadBalancer
```

- `nlb` — camada 4, alta performance, preserva IP de origem. Default razoável.
- `scheme: internal` quando o consumidor está na VPC e não na internet. **Confira este campo
  toda vez**: `internet-facing` por engano expõe o serviço ao mundo.
- Com o AWS Load Balancer Controller instalado, o conjunto de anotações é outro
  (`service.beta.kubernetes.io/aws-load-balancer-type: external` +
  `nlb-target-type: ip`). Verifique se o controller existe no cluster antes de escolher — as
  anotações do controller são ignoradas se ele não estiver lá, e o resultado é um LB que não
  se comporta como o manifesto diz.

Este projeto provisiona EKS via `terraform/` — confirme lá o que está instalado em vez de supor.

## Quando trocar LoadBalancers por Ingress

Um LB por Service não escala: cada um é um recurso pago, com seu próprio IP/DNS e seu próprio
certificado para gerenciar. A partir do **segundo** serviço HTTP exposto, um Ingress na frente
de Services `ClusterIP` costuma valer mais — um balanceador só, roteamento por host/path,
TLS centralizado.

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: kube-news
  namespace: kube-news
  labels:
    app.kubernetes.io/name: kube-news
    app.kubernetes.io/instance: kube-news-dev
    app.kubernetes.io/part-of: kube-news
    app.kubernetes.io/managed-by: kubectl
spec:
  ingressClassName: nginx          # precisa existir um controller com esta classe
  rules:
    - host: kube-news.exemplo.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: kube-news
                port:
                  name: http       # nome da porta do Service
```

Ingress **exige um controller instalado** no cluster (ingress-nginx, AWS LB Controller,
Traefik). Sem controller, o objeto é criado e nada acontece — não há erro, só um Ingress sem
endereço. Cheque antes:

```bash
kubectl get ingressclass
```

## NodePort

Abre a mesma porta alta (30000–32767) em **todos** os nós. Usável em lab e em kind/minikube;
em produção significa depender do IP do nó, que muda quando o nó é substituído.

```yaml
spec:
  type: NodePort
  ports:
    - name: http
      port: 80
      targetPort: http
      nodePort: 30080     # opcional; sem isto o cluster sorteia
```
