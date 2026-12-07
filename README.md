# Mini-projet Virtualisation et Cloud Computing

Migration d'une application web **Node.js + Nginx + MySQL** d'un environnement local (VirtualBox + Vagrant, 2 VM) vers **AWS** (VPC, EC2, RDS MySQL, Security Groups).

Equipe : Hadil et Wejdene.

## Architecture

```
LOCAL                                      AWS
PC -> localhost:8080                       Internet -> IGW -> VPC 10.0.0.0/16
  VM web 192.168.56.10                       subnet public : EC2 (Nginx + Node.js)  [sg-web]
    Nginx :80 -> Node.js :3000               subnets prives : RDS MySQL             [sg-db : 3306 depuis sg-web]
  VM db  192.168.56.11
    MySQL :3306
```

Le **meme script** `scripts/setup-web.sh` sert en local et sur AWS : seules les variables changent (`DB_HOST`, `ENV_NAME`, ...).

```
Vagrantfile
app/      server.js, package.json
db/       schema.sql, tasksdb_dump.sql (export de la base locale)
scripts/  setup-db.sh, setup-web.sh
docs/     schema-local.drawio et .png (architecture locale a 2 VM)
Le rapport/   rapport .docx
preuves/  preuves de l'etape precedente (captures, exports)
```

## 1. Local (VirtualBox + Vagrant)

Prerequis : VirtualBox, Vagrant, Git, virtualisation activee dans le BIOS.

```bash
vagrant up          # cree la VM db puis la VM web (10 a 20 min la 1re fois)
vagrant status      # les 2 VM doivent etre "running"
```

Application : **http://localhost:8080** (affiche `LOCAL-VirtualBox`, les 3 taches et un formulaire d'ajout).

Verifications depuis la VM web :

```bash
vagrant ssh web
systemctl status webapp nginx
mysql -h 192.168.56.11 -u appuser -pAppPass2026 -e "SELECT * FROM tasksdb.tasks;"
journalctl -u webapp -n 50      # logs de l'application
```

Commandes utiles : `vagrant halt`, `vagrant provision`, `vagrant reload --provision`, `vagrant destroy -f`.

## 2. Exporter la base (pour la migration)

```bash
vagrant ssh db -c "sudo mysqldump --databases tasksdb --single-transaction --no-tablespaces > /vagrant/db/tasksdb_dump.sql"
```

Le fichier apparait dans `db/` grace au dossier partage `/vagrant`. Verifier qu'il n'est pas vide, puis `git add db/tasksdb_dump.sql`, `git commit`, `git push`.

## 3. AWS (Learner Lab, region us-east-1)

Creer dans la console : VPC (assistant "VPC and more", 2 AZ, 2 subnets publics, 2 prives, **sans NAT Gateway**), Security Groups `sg-web` (80 depuis tout le monde, 22 depuis My IP) et `sg-db` (3306 depuis `sg-web`), cle `mini-projet-key.pem`, RDS MySQL `mini-projet-db` (Public access = No, `sg-db`, base initiale `tasksdb`), EC2 Ubuntu 22.04 `web-server` (subnet public, `sg-web`) + Elastic IP.

```bash
ssh -i mini-projet-key.pem ubuntu@IP_PUBLIQUE
sudo apt-get update -y && sudo apt-get install -y git mysql-client
git clone https://github.com/TON_COMPTE/mini-projet-cloud.git && cd mini-projet-cloud

# Test de liaison EC2 -> RDS
mysql -h ENDPOINT_RDS -u admin -p -e "SELECT VERSION();"

# Migration des donnees (dump local -> RDS)
mysql -h ENDPOINT_RDS -u admin -p < db/tasksdb_dump.sql
mysql -h ENDPOINT_RDS -u admin -p -e "
CREATE USER IF NOT EXISTS 'appuser'@'%' IDENTIFIED BY 'AppPass2026';
GRANT ALL PRIVILEGES ON tasksdb.* TO 'appuser'@'%';
FLUSH PRIVILEGES;"

# Deploiement : le MEME script que le local, avec d'autres variables
sudo env DB_HOST=ENDPOINT_RDS DB_USER=appuser DB_PASSWORD=AppPass2026 \
  ENV_NAME=AWS-EC2 APP_SRC=$(pwd)/app bash scripts/setup-web.sh
```

Application : `http://IP_PUBLIQUE` (affiche `AWS-EC2` et l'endpoint RDS).

Diagnostic : `systemctl status webapp nginx`, `journalctl -u webapp -n 50`, `curl -i http://127.0.0.1/health`.

## Securite

- RDS dans des sous-reseaux prives, sans IP publique, accessible uniquement depuis `sg-web`.
- Utilisateur applicatif `appuser` limite a la base `tasksdb` (en local : uniquement depuis `192.168.56.%`).
- Node.js ecoute sur `127.0.0.1` : seul Nginx est expose. Requetes SQL parametrees, echappement HTML (XSS).
- Secrets dans `/etc/webapp.env` (chmod 600), jamais dans le code. Ne jamais pousser `*.pem` (exclu par `.gitignore`).
- `AppPass2026` est un mot de passe de demonstration : en production, utiliser un secret distinct (AWS Secrets Manager).
