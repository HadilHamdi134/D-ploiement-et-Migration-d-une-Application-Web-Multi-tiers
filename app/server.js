'use strict';

const express = require('express');
const mysql = require('mysql2/promise');

const PORT = Number(process.env.PORT) || 3000;
const MAX_TITLE = 255;

const app = express();
app.disable('x-powered-by');
app.set('trust proxy', 'loopback'); // l'app est derriere Nginx (127.0.0.1)
app.use(express.urlencoded({ extended: false }));

const pool = mysql.createPool({
  host: process.env.DB_HOST,
  port: Number(process.env.DB_PORT) || 3306,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  charset: 'UTF8MB4_UNICODE_CI', // sinon accents/emojis peuvent etre mal encodes
  // TLS vers MySQL/RDS. Indispensable : apres un redemarrage de la base, le cache d'authentification
  // caching_sha2_password est vide et mysql2 refuse l'echange de cle RSA sur une connexion non chiffree
  // ("needs the server's RSA public key"). Certificat auto-signe en local => pas de verification de la CA.
  // DB_SSL=false pour desactiver (base sans TLS).
  ssl: process.env.DB_SSL === 'false' ? undefined : { rejectUnauthorized: false },
  connectionLimit: 5,
  connectTimeout: 5000          // echec rapide si la base est injoignable (ex. Security Group)
});

// Echappement HTML (protection XSS)
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

app.get('/', async (req, res) => {
  try {
    const [rows] = await pool.query('SELECT id, title FROM tasks ORDER BY id DESC');
    const [[info]] = await pool.query('SELECT VERSION() AS version');
    const items = rows.map((r) => `<li>${esc(r.title)}</li>`).join('');
    res.send(`<!DOCTYPE html><html><head><meta charset="utf-8">
  <title>Mini-projet Cloud</title></head>
  <body style="font-family:Arial;max-width:600px;margin:40px auto">
    <h1>Mini-projet Virtualisation et Cloud</h1>
    <p><b>Environnement :</b> ${esc(process.env.ENV_NAME)}<br>
       <b>Base de donn&eacute;es :</b> ${esc(process.env.DB_HOST)} (MySQL ${esc(info.version)})</p>
    <form method="POST" action="/add">
      <input name="title" placeholder="Nouvelle t&acirc;che" maxlength="${MAX_TITLE}" required>
      <button>Ajouter</button>
    </form>
    <ul>${items}</ul>
  </body></html>`);
  } catch (e) {
    res.status(500).send('Erreur base de donn&eacute;es : ' + esc(e.message));
  }
});

app.post('/add', async (req, res) => {
  const title = String((req.body && req.body.title) || '').trim();
  if (!title || title.length > MAX_TITLE) {
    return res.status(400).send('Titre invalide (1 a ' + MAX_TITLE + ' caracteres).');
  }
  try {
    // Requete parametree (?) : protection contre l'injection SQL
    await pool.query('INSERT INTO tasks (title) VALUES (?)', [title]);
    res.redirect('/');
  } catch (e) {
    // Sans try/catch, une base injoignable fait planter l'application (Express 4)
    res.status(500).send('Erreur base de donn&eacute;es : ' + esc(e.message));
  }
});

// Sonde de vie : ne depend pas de la base
app.get('/health', (req, res) => res.send('OK'));

// Derniere protection : une erreur inattendue ne doit jamais tuer le process
app.use((err, req, res, next) => { // eslint-disable-line no-unused-vars
  console.error(err);
  res.status(500).send('Erreur interne.');
});

// 127.0.0.1 : Node n'est jamais expose directement, seul Nginx (port 80) l'est
const server = app.listen(PORT, '127.0.0.1', () => {
  console.log(`Application demarree sur 127.0.0.1:${PORT} (env=${process.env.ENV_NAME}, db=${process.env.DB_HOST})`);
});

const shutdown = () => {
  server.close(() => pool.end().finally(() => process.exit(0)));
  setTimeout(() => process.exit(0), 5000).unref();
};
process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
