# syntax=docker/dockerfile:1

# Contexto de build é src/, não a raiz: é aqui que moram package.json e package-lock.json.
#   docker buildx build --platform linux/amd64 -t kube-news:vNN -f src/Dockerfile src/ --load

FROM node:24-alpine AS deps
WORKDIR /app
# Manifesto e lockfile antes do código: mudança de source não invalida o cache de dependências.
COPY package.json package-lock.json ./
# npm ci instala exatamente o lockfile e falha se ele estiver dessincronizado.
RUN npm ci --omit=dev

FROM node:24-alpine AS runtime
# NODE_ENV só no runtime: no estágio de deps ele mudaria o que o npm instala.
ENV NODE_ENV=production
WORKDIR /app

COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY server.js middleware.js system-life.js ./
COPY models ./models
COPY views ./views
COPY static ./static

# express.static('static') e as views EJS resolvem por cwd, não por __dirname.
# O WORKDIR acima é o que faz esses caminhos existirem — mudá-lo serve páginas sem CSS,
# em silêncio, com /health ainda respondendo 200.

# A imagem oficial já traz o usuário 'node'. node_modules fica de root: a app não reescreve
# o próprio código.
USER node

EXPOSE 8080

# Alpine não tem curl — a sonda usa o próprio Node.
HEALTHCHECK --interval=10s --timeout=5s --start-period=20s --retries=5 \
  CMD node -e "require('http').get('http://127.0.0.1:8080/health',r=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"

# Exec form, node direto. Nunca 'npm start': o npm viraria PID 1 e não repassaria SIGTERM,
# custando 10s de timeout em todo compose down e rolling update.
CMD ["node", "server.js"]
