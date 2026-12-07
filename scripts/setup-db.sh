#!/bin/bash
# VM "db" (local) : installe MySQL, l'ouvre au reseau prive et cree la base + l'utilisateur applicatif.
# Sur AWS ce script n'est PAS utilise : la base est RDS (voir README).
# Relancable sans danger (idempotent). Teste sur Ubuntu 22.04.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

DB_NAME="${DB_NAME:-tasksdb}"
DB_USER="${DB_USER:-appuser}"
DB_PASSWORD="${DB_PASSWORD:-AppPass2026}"            # mot de passe de DEMONSTRATION, local uniquement
DB_ALLOWED_HOST="${DB_ALLOWED_HOST:-192.168.56.%}"   # seul le reseau prive host-only peut se connecter
SCHEMA="${SCHEMA:-/vagrant/db/schema.sql}"

if [ "$(id -u)" -ne 0 ]; then
  echo "Erreur : lancer ce script en root (sudo bash $0)" >&2
  exit 1
fi

# Litteral SQL sur : \ et ' echappes, pour qu'un mot de passe avec des caracteres speciaux ne casse pas la requete.
sqlq() { local v="${1//\\/\\\\}"; printf '%s' "${v//\'/\'\'}"; }
SQL_PASSWORD="$(sqlq "$DB_PASSWORD")"

APT_GET=(apt-get -o DPkg::Lock::Timeout=300 -y)
"${APT_GET[@]}" update
"${APT_GET[@]}" install mysql-server

# Par defaut MySQL n'ecoute que sur 127.0.0.1 : on l'ouvre au reseau prive.
# Fichier dedie charge en dernier (zz-) : plus fiable qu'un sed sur mysqld.cnf.
cat > /etc/mysql/mysql.conf.d/zz-network.cnf <<'EOF'
[mysqld]
bind-address = 0.0.0.0
skip-name-resolve
EOF
systemctl enable mysql
systemctl restart mysql

# Attendre que MySQL accepte les connexions
for i in $(seq 1 30); do
  mysqladmin ping --silent && break
  sleep 1
done
mysqladmin ping --silent

# Base + utilisateur dedie (moindre privilege : une seule base, un seul reseau)
mysql <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4;
CREATE USER IF NOT EXISTS '${DB_USER}'@'${DB_ALLOWED_HOST}' IDENTIFIED BY '${SQL_PASSWORD}';
ALTER USER '${DB_USER}'@'${DB_ALLOWED_HOST}' IDENTIFIED BY '${SQL_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'${DB_ALLOWED_HOST}';
FLUSH PRIVILEGES;
SQL

# Schema + donnees initiales
if [ -f "$SCHEMA" ]; then
  mysql --default-character-set=utf8mb4 "$DB_NAME" < "$SCHEMA"
else
  echo "Erreur : schema introuvable : $SCHEMA" >&2
  exit 1
fi

echo "Base '${DB_NAME}' prete (MySQL ecoute sur : $(ss -ltnH 'sport = :3306' | awk '{print $4}' | paste -sd' '))."
