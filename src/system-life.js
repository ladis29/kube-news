var express = require('express');
var router = express.Router();
const os = require('os')
const models = require('./models/post')

let isHealth = true;
let readTime = new Date(Date.now());
let isRead = () => { 
    return readTime < new Date(Date.now());
};

// Readiness = "posso receber tráfego". Duas condições: o timer de caos (unreadyfor) e o
// banco alcançável — sem banco a app responde, mas erra em '/' e '/post'.
// Liveness (/health) continua respondendo só "o processo está vivo".
router.get('/ready', async (req, res) => {

    if (!isRead()) {
        res.statusCode = 500;
        return res.send('');
    }

    if (!await models.isDatabaseReady()) {
        res.statusCode = 500;
        return res.send('');
    }

    res.statusCode = 200;
    return res.send('Ok');
});

router.get('/health', (req, res) => {
    
    res.json({
        state: 'up',
        machine: os.hostname()
    });
});

router.put('/unhealth', (req, res) => {

    isHealth = false;
    res.send("OK");
});

router.put('/unreadyfor/:seconds', (req, res) => {
    
    const dado = new Date(new Date(Date.now()).getTime() + (1000 * req.params.seconds));
    readTime = dado;    
    res.send("OK");
});

var healthMid = function (req, res, next) {
    
    if (isHealth) {
        next();
    } else {
        res.statusCode = 500;
        return res.send('');
    }   
};

exports.routers = router;
exports.middlewares = { healthMid };