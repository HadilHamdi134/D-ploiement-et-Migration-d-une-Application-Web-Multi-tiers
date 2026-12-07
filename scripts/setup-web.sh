#!/bin/bash
# Serveur web : Nginx (port 80) -> Node.js (port 3000) -> MySQL.
# MEME script en local (Vagrant) et sur AWS (EC2) : seules les variables changent.
#
#   Local : lance automatiquement par Vagrant (valeurs par defaut ci-dessous)
#   AWS   : exporter DB_HOST, DB_USER, DB_PASSWORD, ENV_NAME, DB_SSL, APP_SRC puis
#           sudo --preserve-env=DB_HOST,DB_USER,DB_PASSWORD,ENV_NAME,DB_SSL,APP_SRC bash scripts/setup-web.sh
#           (le mot de passe ne passe ainsi jamais dans la ligne de commande ; voir README, section AWS)
#
# Relancable sans danger (idempotent). Teste sur Ubuntu 22.04.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

LOCAL_DB_HOST="192.168.56.11"

# Hors environnement local, le mot de passe doit etre fourni : pas de valeur de demonstration par defaut.
if [ -z "${DB_PASSWORD+x}" ] && [ "${DB_HOST:-$LOCAL_DB_HOST}" != "$LOCAL_DB_HOST" ]; then
  echo "Erreur : DB_PASSWORD est obligatoire quand DB_HOST n'est pas la base locale ($LOCAL_DB_HOST)." >&2
  exit 1
fi

# Variables (valeurs par defaut = environnement local, modifiables a l'appel)
DB_HOST="${DB_HOST:-$LOCAL_DB_HOST}"
DB_USER="${DB_USER:-appuser}"
DB_PASSWORD="${DB_PASSWORD:-AppPass2026}"   # mot de passe de DEMONSTRATION, local uniquement
DB_NAME="${DB_NAME:-tasksdb}"
ENV_NAME="${ENV_NAME:-LOCAL-VirtualBox}"
DB_SSL="${DB_SSL:-true}"          # connexion chiffree (TLS) vers la base ; false si la base ne supporte pas TLS
APP_SRC="${APP_SRC:-/vagrant/app}"
NODE_MAJOR="${NODE_MAJOR:-22}"

if [ "$(id -u)" -ne 0 ]; then
  echo "Erreur : lancer ce script en root (sudo --preserve-env=... bash $0)" >&2
  exit 1
fi
if [ ! -f "$APP_SRC/package.json" ]; then
  echo "Erreur : $APP_SRC/package.json introuvable (APP_SRC incorrect ?)" >&2
  exit 1
fi

# Sur une machine fraiche (EC2), unattended-upgrades peut tenir le verrou dpkg au 1er demarrage : on attend.
APT_GET=(apt-get -o DPkg::Lock::Timeout=300 -y)

# 1. Installer Nginx, client MySQL, Node.js
"${APT_GET[@]}" update
"${APT_GET[@]}" install nginx curl ca-certificates gnupg mysql-client
if ! command -v node >/dev/null 2>&1 || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 18 ]; then
  curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | bash -
  "${APT_GET[@]}" install nodejs
fi

# 2. Copier l'application (sans node_modules de l'hote) et installer ses dependances
mkdir -p /opt/webapp
(cd "$APP_SRC" && tar --exclude=node_modules -cf - .) | tar -xf - -C /opt/webapp
cd /opt/webapp
if [ -f package-lock.json ]; then
  npm ci --omit=dev --no-audit --no-fund        # versions exactes du package-lock.json
else
  npm install --omit=dev --no-audit --no-fund
fi
chown -R root:root /opt/webapp
chmod -R go-w /opt/webapp

# 3. Fichier de configuration (les secrets ne sont pas dans le code).
# Valeurs entre guillemets, avec \ et " echappes : un mot de passe contenant des caracteres speciaux
# (# $ " \ espace ...) est ainsi lu tel quel par systemd.
envq() { local v="${1//\\/\\\\}"; v="${v//\"/\\\"}"; printf '"%s"' "$v"; }
umask 077
cat > /etc/webapp.env <<EOF
DB_HOST=$(envq "$DB_HOST")
DB_USER=$(envq "$DB_USER")
DB_PASSWORD=$(envq "$DB_PASSWORD")
DB_NAME=$(envq "$DB_NAME")
ENV_NAME=$(envq "$ENV_NAME")
DB_SSL=$(envq "$DB_SSL")
EOF
chmod 600 /etc/webapp.env
umask 022

# 4. Service systemd : demarre l'app au boot et la relance si elle plante
cat > /etc/systemd/system/webapp.service <<'EOF'
[Unit]
Description=Mini projet - application Node.js
After=network.target

[Service]
EnvironmentFile=/etc/webapp.env
WorkingDirectory=/opt/webapp
ExecStart=/usr/bin/node server.js
Restart=always
RestartSec=2
User=www-data
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF

# 5. Nginx en reverse proxy : port 80 -> Node.js (port 3000)
cat > /etc/nginx/sites-available/webapp <<'EOF'
server {
  listen 80 default_server;
  listen [::]:80 default_server;
  server_name _;
  location / {
    proxy_pass http://127.0.0.1:3000;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_connect_timeout 5s;
    proxy_read_timeout 30s;
  }
}
EOF
ln -sf /etc/nginx/sites-available/webapp /etc/nginx/sites-enabled/webapp
rm -f /etc/nginx/sites-enabled/default
nginx -t

systemctl daemon-reload
systemctl enable webapp
systemctl restart webapp      # restart (et non --now) : prend en compte une config modifiee
systemctl enable nginx
systemctl restart nginx

# 6. Verifications
for i in $(seq 1 30); do
  curl -fs http://127.0.0.1/health >/dev/null 2>&1 && break
  sleep 1
done
if curl -fs http://127.0.0.1/health >/dev/null 2>&1; then
  echo "[OK] Nginx -> Node.js repond sur /health"
else
  echo "[ERREUR] l'application ne repond pas : voir 'journalctl -u webapp -n 50'" >&2
  exit 1
fi
# La base peut ne pas etre prete (ex. VM db pas encore demarree) : simple avertissement, pas un echec.
if MYSQL_PWD="$DB_PASSWORD" timeout 15 mysql -h "$DB_HOST" -u "$DB_USER" "$DB_NAME" -e 'SELECT 1' >/dev/null 2>&1; then
  echo "[OK] Connexion a la base $DB_HOST"
else
  echo "[ATTENTION] connexion a la base $DB_HOST impossible (base demarree ? Security Group ? utilisateur cree ? mot de passe ?)" >&2
fi

echo "Deploiement termine (ENV_NAME=$ENV_NAME)."
