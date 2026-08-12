# Serviços de dependência

Como declarar no `docker-compose.yml` os serviços que a aplicação consome. Só inclua o que a
aplicação **realmente** usa — descubra lendo o manifesto e o código de configuração, não pelo
que é comum no ecossistema.

> **Status:** PostgreSQL e MongoDB validados em execuções reais (build, up, healthy, escrita e
> leitura pela aplicação, persistência após restart). MySQL, Redis e RabbitMQ escritos a partir
> de conhecimento, seguindo o mesmo padrão — confira o healthcheck ao usá-los pela primeira vez.

## Regras que valem para todos

- **Fixe a versão da imagem** numa major compatível com o driver que a aplicação usa.
- **Não publique porta no host.** O banco só precisa ser alcançável na rede do compose. Expor
  `5432:5432` colide com um Postgres local e abre o serviço para a máquina inteira. Publique
  apenas se você realmente for conectar com um cliente externo.
- **Volume nomeado** para qualquer serviço com estado — sem ele, os dados morrem a cada
  recriação do container.
- **Healthcheck real + `depends_on: condition: service_healthy`** na aplicação. "Container
  iniciado" não é "pronto para aceitar conexão": o Postgres, por exemplo, sobe, executa o
  initdb, reinicia internamente e só então aceita conexões.
- **As env vars da aplicação usam os nomes que o código lê** e apontam para o nome do serviço
  (`DB_HOST: db`), nunca `localhost` — dentro do container, `localhost` é o próprio container.

## PostgreSQL

```yaml
  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_DB: appdb
      POSTGRES_USER: app
      POSTGRES_PASSWORD: "senha"
    volumes:
      - db-data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U app -d appdb"]
      interval: 5s
      timeout: 5s
      retries: 10
      start_period: 10s
```

Passe **`-U` e `-d`**: um `pg_isready` pelado responde "pronto" assim que o servidor sobe, antes
de o banco nomeado existir — a aplicação conecta e recebe "database does not exist". `CMD-SHELL`
é necessário se você usar interpolação `${VAR:-default}`.

## MongoDB

```yaml
  mongo:
    image: mongo:7.0
    volumes:
      - mongo-data:/data/db
    healthcheck:
      test: ["CMD", "mongosh", "--quiet", "--eval", "db.adminCommand('ping').ok"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 20s
```

Use `mongosh` — o shell legado `mongo` foi removido no MongoDB 6+. O `start_period` de 20s cobre
a inicialização do journal no primeiro boot. Se o código não configura autenticação, suba sem
auth e não invente `MONGO_INITDB_ROOT_USERNAME`: isso quebraria a connection string da aplicação.

## MySQL / MariaDB

```yaml
  db:
    image: mysql:8.4
    environment:
      MYSQL_DATABASE: appdb
      MYSQL_USER: app
      MYSQL_PASSWORD: "senha"
      MYSQL_ROOT_PASSWORD: "senha-root"
    volumes:
      - db-data:/var/lib/mysql
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "127.0.0.1", "-uapp", "-psenha"]
      interval: 5s
      timeout: 5s
      retries: 10
      start_period: 20s
```

Use `-h 127.0.0.1` e não `localhost`: com `localhost` o cliente tenta o socket Unix, que responde
antes de a rede estar pronta.

## Redis

```yaml
  cache:
    image: redis:7-alpine
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 3s
      retries: 5
```

Cache puro não precisa de volume. Só adicione `redis-data:/data` (com `--appendonly yes`) se a
aplicação usa o Redis como armazenamento durável, não como cache descartável.

## RabbitMQ

```yaml
  queue:
    image: rabbitmq:3.13-management-alpine
    volumes:
      - queue-data:/var/lib/rabbitmq
    healthcheck:
      test: ["CMD", "rabbitmq-diagnostics", "-q", "ping"]
      interval: 10s
      timeout: 10s
      retries: 5
      start_period: 30s
```

O RabbitMQ demora bem mais para ficar pronto que um banco — não reduza o `start_period`.

## Esqueleto do compose

```yaml
services:
  app:
    build:
      context: ./src          # o diretório do manifesto, nem sempre a raiz
    ports:
      - "8080:8080"
    environment:
      DB_HOST: db             # nome do serviço, nunca localhost
      DB_PORT: 5432
      DB_DATABASE: appdb
      DB_USERNAME: app
      DB_PASSWORD: "senha"
    depends_on:
      db:
        condition: service_healthy
    restart: unless-stopped

  db:
    image: postgres:16-alpine
    # ... conforme acima

volumes:
  db-data:
```

Note o que **não** está aqui: `container_name:` e `image:` com tag genérica no serviço da
aplicação. Nomes fixos colidem quando outro stack roda na mesma máquina, e uma tag compartilhada
pode ser sobrescrita por um build concorrente — o que já produziu validação enganosa, com o
container inspecionado exibindo um usuário que aquele Dockerfile não criava. Deixe o compose
derivar os nomes do projeto.
