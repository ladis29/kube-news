const sequelize = require('sequelize');

// Função para converter string em boolean
const strToBool = (value) => {
  return value === 'true';
};

const DB_DATABASE = process.env.DB_DATABASE || "kubedevnews";
const DB_USERNAME = process.env.DB_USERNAME || "kubedevnews";
const DB_PASSWORD = process.env.DB_PASSWORD || "Pg#123";
const DB_HOST = process.env.DB_HOST || "localhost";
const DB_PORT = parseInt(process.env.DB_PORT, 10) || 5432; 
const DB_SSL_REQUIRE =  strToBool(process.env.DB_SSL_REQUIRE) || false;

// Quando false, o boot volta a morrer se o banco não estiver de pé — é o modo de falha
// do Problema 5 do runbook, mantido como material didático.
const DB_BOOT_RETRY = process.env.DB_BOOT_RETRY !== 'false';

const seque = new sequelize.Sequelize(DB_DATABASE, DB_USERNAME, DB_PASSWORD, {
    host: DB_HOST,
    port: DB_PORT,
    dialect: 'postgres',
    dialectOptions: {
      ssl: DB_SSL_REQUIRE ? {
        require: true,
        rejectUnauthorized: false
      } : false
    }
  });

class Post extends sequelize.Model {
  
  save() {
    
    console.log('Entrou')
    super.save();
  }
}

Post.init({
  title: {
    type: sequelize.DataTypes.STRING,
    require: true
  },
  summary: {
    type: sequelize.DataTypes.STRING,
    require: true
  },
  publishDate: {
    type: sequelize.DataTypes.DATEONLY,
    require: true
  },
  content: {
    type: sequelize.DataTypes.STRING(2000),
    require: true
  },
}, {
  sequelize: seque, // We need to pass the connection instance
  modelName: 'Post' // We need to choose the model name
})

const espera = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// Espera o banco em vez de morrer no boot. Backoff exponencial com teto de 30s e
// tentativas infinitas: quem decide desistir é o orquestrador, não a aplicação.
exports.initDatabase = async () => {
    let tentativa = 0;

    for (;;) {
        try {
            await seque.sync({ alter: true });
            console.log('Banco conectado e schema sincronizado');
            return;
        } catch (erro) {
            // Sem retry, o throw vira unhandled rejection e derruba o processo — de propósito.
            if (!DB_BOOT_RETRY) throw erro;

            tentativa++;
            const atraso = Math.min(1000 * 2 ** (tentativa - 1), 30000);
            console.error(
                `Falha ao conectar no banco (tentativa ${tentativa}): ${erro.message}. ` +
                `Nova tentativa em ${atraso / 1000}s`
            );
            await espera(atraso);
        }
    }
}

// Checagem ao vivo, não flag em memória: o banco pode cair depois do boot bem-sucedido.
exports.isDatabaseReady = async () => {
    try {
        await seque.authenticate();
        return true;
    } catch (erro) {
        return false;
    }
}

exports.Post = Post;

