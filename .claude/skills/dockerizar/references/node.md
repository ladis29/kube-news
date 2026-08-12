# Node.js

> **Status: validado.** Os padrões abaixo foram buildados, subidos e testados de ponta a ponta
> em eval com Express + Mongoose + MongoDB, e em produção interna com Express + Sequelize +
> PostgreSQL.

## Imagens base

Use a major que o projeto declara em `engines.node` ou `.nvmrc`; na ausência de declaração, a
LTS atual. A variante `-alpine` é suficiente para a maioria das apps — só troque por `-slim`
(Debian) se alguma dependência precisar compilar módulo nativo com glibc.

```dockerfile
FROM node:22-alpine AS deps
FROM node:22-alpine AS runtime
```

## Dependências e cópia entre estágios

Copie manifesto **e lockfile** antes do código, para a camada de dependências sobreviver a
mudanças de source:

```dockerfile
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
```

`npm ci` (não `npm install`) instala exatamente o lockfile e falha se ele estiver dessincronizado
— é o que torna o build reprodutível. `--omit=dev` mantém devDependencies (nodemon, jest,
eslint) fora da imagem final.

No estágio de runtime, copie o `node_modules` pronto e **liste os fontes explicitamente** em vez
de `COPY . .`, para não arrastar arquivo que o `.dockerignore` deixou passar:

```dockerfile
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY index.js ./
```

Se o projeto tem muitos diretórios de source, `COPY . .` com um `.dockerignore` rigoroso é
aceitável — foi o que o kube-news usou, com `--chown=node:node`.

Outros gerenciadores: `yarn install --frozen-lockfile --production`,
`pnpm install --frozen-lockfile --prod`. Se houver etapa de build (TypeScript, bundler), ela
vira um terceiro estágio e o runtime copia só `dist/` + `node_modules` de produção.

## Usuário não-root

A imagem oficial **já traz** um usuário `node`. Não crie outro:

```dockerfile
USER node
```

Copiar o `node_modules` sem `--chown` deixa os arquivos como root e legíveis por todos, o que é
aceitável e até preferível: a aplicação não consegue reescrever o próprio código.

## HEALTHCHECK sem curl

A imagem alpine não tem `curl`. Use o próprio Node. A forma mais valiosa **assere o payload**,
não só o status — assim o container só fica healthy quando a dependência está de fato conectada,
e não quando a porta meramente responde:

```dockerfile
HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=5 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||3000)+'/health').then(r=>r.json()).then(j=>process.exit(j.db==='connected'?0:1)).catch(()=>process.exit(1))"
```

`fetch` global exige Node 18+. Em versões anteriores, use `http` com callback — funciona em
qualquer versão e o `.on('error')` já cobre conexão recusada:

```dockerfile
CMD node -e "require('http').get('http://127.0.0.1:3000/health',r=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"
```

O `start-period` precisa cobrir a latência de conexão com o banco (15–20s com Mongoose).

## Env vars

```dockerfile
ENV NODE_ENV=production
```

Declare **apenas no estágio de runtime**. Se estiver no estágio de deps, alguns fluxos de
instalação mudam de comportamento e você pode perder dependências que o build precisa.

## CMD

```dockerfile
CMD ["node", "index.js"]
```

Exec form, invocando o node diretamente. **Nunca `npm start`**: o npm vira PID 1, não repassa
SIGTERM ao processo filho, e o container passa a levar 10s de timeout para morrer em todo
`docker compose down` ou rolling update.

## .dockerignore

```
node_modules
npm-debug.log*
.git
.gitignore
.env
.env.*
Dockerfile
.dockerignore
docker-compose.yml
docker-compose.*.yml
*.md
.vscode
.idea
coverage
```

`node_modules` é a primeira linha por um motivo: sem ela, o `node_modules` compilado no host
entra no contexto e sobrescreve o que foi instalado dentro da imagem — módulos nativos
compilados para glibc quebram numa imagem alpine (musl).

## Exemplo completo

```dockerfile
FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

FROM node:22-alpine AS runtime
ENV NODE_ENV=production
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY index.js ./
USER node
EXPOSE 3000
HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=5 \
  CMD node -e "fetch('http://127.0.0.1:3000/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "index.js"]
```
