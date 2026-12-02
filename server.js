const express = require('express');
const mysql = require('mysql2/promise');
const app = express();
app.use(express.urlencoded({ extended: true }));
const pool = mysql.createPool({
  host: process.env.DB_HOST,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  connectionLimit: 5
});
const esc = (s) => String(s).replace(/[&<>"']/g, c =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
app.get('/', async (req, res) => {
  try {
    const [rows] = await pool.query('SELECT * FROM tasks ORDER BY id DESC');
    const [[info]] = await pool.query('SELECT VERSION() AS version');
    const items = rows.map(r => `<li>${esc(r.title)}</li>`).join('');
    res.send(`<!DOCTYPE html><html><head><meta charset="utf-8">
      <title>Mini-projet Cloud</title></head>
      <body style="font-family:Arial;max-width:600px;margin:40px auto">
        <h1>Mini-projet Virtualisation et Cloud</h1>
        <p><b>Environnement :</b> ${esc(process.env.ENV_NAME)}<br>
           <b>Base de données :</b> ${esc(process.env.DB_HOST)} (MySQL ${esc(info.version)})</p>
        <form method="POST" action="/add">
          <input name="title" placeholder="Nouvelle tâche" required>
          <button>Ajouter</button>
        </form>
        <ul>${items}</ul>
      </body></html>`);
  } catch (e) {
    res.status(500).send('Erreur base de données : ' + esc(e.message));
  }
});
app.post('/add', async (req, res) => {
  await pool.query('INSERT INTO tasks (title) VALUES (?)', [req.body.title]);
  res.redirect('/');
});
app.get('/health', (req, res) => res.send('OK'));
app.listen(3000, '127.0.0.1');
