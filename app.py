from flask import Flask, render_template
import socket
import os
import pymysql

app = Flask(__name__)

DB = dict(
    host=os.environ.get("DB_HOST", "localhost"),
    user=os.environ.get("DB_USER", "appuser"),
    password=os.environ.get("DB_PASSWORD", "AppPass2026"),
    database=os.environ.get("DB_NAME", "projet"),
    connect_timeout=5,
)

@app.route("/")
def index():
    etudiants, error = [], None
    try:
        conn = pymysql.connect(**DB)
        with conn.cursor() as cur:
            cur.execute("SELECT id, nom FROM etudiants ORDER BY id")
            etudiants = cur.fetchall()
        conn.close()
    except Exception as e:
        error = str(e)
    return render_template("index.html", host=socket.gethostname(),
                           db_host=DB["host"], etudiants=etudiants, error=error)

@app.route("/health")
def health():
    return "OK"

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)