const express = require('express');
const app = express();
const models = require('./models/post')
const bodyParser = require('body-parser')
const promBundle = require("express-prom-bundle");
const config = require('./system-life');
const middlewares = require('./middleware')

const metricsMiddleware = promBundle({
    includeMethod: true, 
    includePath: true, 
    includeStatusCode: true, 
    includeUp: true,
    promClient: {
        collectDefaultMetrics: {
        }
      }
});

app.use(middlewares.countRequests)
app.use(metricsMiddleware)
app.use(config.middlewares.healthMid);
app.use('/', config.routers);
app.use(express.static('static'));
app.use(bodyParser.urlencoded({ extended: false }))
app.use(bodyParser.json())
app.set('view engine', 'ejs');


app.get('/post', (req, res) => {
    res.render('edit-news', {post: {title: "", content: "", summary: ""}, valido: true});
});

app.post('/post', async (req, res) => {

    let valid = true;

    if ((req.body.title.length !== 0 && req.body.title.length < 30) && 
        (req.body.resumo.length !== 0 && req.body.resumo.length < 50) &&
        (req.body.description.length !== 0 && req.body.description.length < 2000)) {
        valid = true;
    } else {
        valid = false;
    }

    if (valid) {
        await models.Post.create({title: req.body.title, content: req.body.description, summary: req.body.resumo, publishDate: Date.now()});
        res.redirect('/');
    } else {
        res.render('edit-news', {post: {title: req.body.title, content: req.body.description, summary: req.body.resumo}, valido: false});
    }
    
});

app.post('/api/post', async (req, res) => {

    console.log(req.body.artigos)
    for(const item of req.body.artigos) {

        await models.Post.create({title: item.title, content: item.description, summary: item.resumo, publishDate: Date.now()});
    }

    // models.Post.create({title: req.body.title, content: req.body.description, summary: req.body.resumo, publishDate: Date.now()});
    res.json(req.body.artigos)
});

app.get('/post/:id', async (req, res) => {

    const post = await models.Post.findByPk(req.params.id);
    res.render('view-news',{post: post});
});


app.get('/', async (req, res) => {

    const posts = await models.Post.findAll();
    res.render('index',{posts: posts});
});

models.initDatabase();
const servidor = app.listen(8080);

console.log('Aplicação rodando na porta 8080');

// O processo é PID 1 dentro do container, e o kernel não aplica disposição padrão de sinal
// ao PID 1: sem este handler o SIGTERM é ignorado, o orquestrador espera o tempo limite
// inteiro e mata com SIGKILL — 10s em todo `compose stop`, 30s em todo rollout no cluster.
// Exec form no CMD resolve o repasse do sinal; o tratamento é aqui.
['SIGTERM', 'SIGINT'].forEach((sinal) => {
    process.on(sinal, () => {
        console.log(`${sinal} recebido, encerrando`);
        servidor.close(() => process.exit(0));
    });
});