# Mini-projet Virtualisation et Cloud Computing

Migration d'une application web **Node.js + Nginx + MySQL** d'un environnement local (VirtualBox + Vagrant, 2 VM) vers **AWS** (VPC, EC2, RDS MySQL, Security Groups).

Équipe : Hadil et Wejdene.

## Architecture

```
LOCAL                                      AWS (us-east-1)
PC -> http://localhost:8080                Internet -> IGW -> VPC 10.0.0.0/16
  VM web 192.168.56.10                       sous-réseau public : EC2 (Nginx + Node.js)   [sg-web : 80 tous, 22 mon IP]
    Nginx :80 -> Node.js :3000               sous-réseaux privés : RDS MySQL              [sg-db  : 3306 depuis sg-web]
  VM db  192.168.56.11
    MySQL :3306
```

Schéma détaillé de l'architecture locale : `docs/schema-local.png` (source modifiable : `docs/schema-local.drawio`).

Le **même script** `scripts/setup-web.sh` déploie le serveur web en local et sur AWS : seules les variables changent.

```
Vagrantfile            2 VM : db (192.168.56.11) puis web (192.168.56.10, port 8080 -> 80)
app/                   server.js, package.json, package-lock.json (Express + mysql2)
scripts/setup-db.sh    VM db : installe MySQL, crée la base et l'utilisateur (local uniquement)
scripts/setup-web.sh   VM web / EC2 : Nginx + Node.js + service systemd webapp
db/schema.sql          schéma + 3 tâches initiales (idempotent)
db/tasksdb_dump.sql    export mysqldump de la base locale, importé dans RDS
docs/                  schéma d'architecture (.drawio et .png)
Le rapport/            rapport .docx
preuves/               preuves de l'étape précédente
```

### Variables de `scripts/setup-web.sh`

| Variable | Local (défaut) | AWS | Rôle |
|---|---|---|---|
| `DB_HOST` | `192.168.56.11` | `<ENDPOINT_RDS>` | adresse de la base |
| `DB_USER` | `appuser` | `appuser` | utilisateur applicatif |
| `DB_PASSWORD` | mot de passe de démonstration (voir `scripts/setup-db.sh`) | `<MOT_DE_PASSE_APPUSER>`, **obligatoire** | si `DB_HOST` n'est pas la base locale et que `DB_PASSWORD` est absent, le script s'arrête |
| `DB_NAME` | `tasksdb` | `tasksdb` | nom de la base |
| `DB_SSL` | `true` | `true` | connexion chiffrée (TLS) vers MySQL / RDS |
| `ENV_NAME` | `LOCAL-VirtualBox` | `AWS-EC2` | texte affiché sur la page |
| `APP_SRC` | `/vagrant/app` | `$HOME/mini-projet-cloud/app` | dossier de l'application à déployer |

Le script est **idempotent** : on peut le relancer sans danger.

---

## 1. Installation locale (VirtualBox + Vagrant)

Prérequis : VirtualBox, Vagrant, Git, virtualisation activée dans le BIOS (VT-x / AMD-V).

```bash
git clone <URL_DU_DEPOT> && cd <DOSSIER_DU_DEPOT>
vagrant up          # crée la VM db puis la VM web (10 à 20 min la 1re fois)
vagrant status      # les 2 VM doivent être "running"
```

Application : **http://localhost:8080** (affiche `LOCAL-VirtualBox`, les 3 tâches et un formulaire d'ajout).

Vérifications :

```bash
curl http://localhost:8080/health                   # OK
vagrant ssh web
  systemctl status webapp nginx --no-pager          # active (running)
  journalctl -u webapp -n 50 --no-pager             # logs de l'application (ajouter sudo si besoin)
  sudo bash -c 'set -a; . /etc/webapp.env; set +a; MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_HOST" -u "$DB_USER" -e "SELECT * FROM tasksdb.tasks;"'
```

Test d'isolation : `vagrant ssh db -c "sudo systemctl stop mysql"`, la page affiche une erreur base de données (HTTP 500) sans planter ; `sudo systemctl start mysql` et elle fonctionne de nouveau.

Commandes utiles : `vagrant halt`, `vagrant provision` (rejoue les scripts), `vagrant reload --provision`, `vagrant destroy -f`.

## 2. Exporter la base (pour la migration)

```bash
vagrant ssh db -c "sudo mysqldump --databases tasksdb --single-transaction --no-tablespaces > /vagrant/db/tasksdb_dump.sql"
```

Le fichier apparaît dans `db/` grâce au dossier partagé `/vagrant`. Le dump contient `CREATE DATABASE IF NOT EXISTS`, donc il s'importe même si la base n'existe pas encore.

---

## 3. Déploiement sur AWS (EC2 + RDS), pas à pas

Les valeurs entre `<...>` sont à remplacer. **Ne mettez jamais de mot de passe ni de clé `.pem` dans le dépôt.**

### 3.0 Règles du Learner Lab

- Démarrer le lab (**Start Lab**), attendre le point vert, ouvrir la console AWS, choisir la région **N. Virginia (us-east-1)**.
- Rester dans le budget : EC2 `t2.micro` ou `t3.micro`, RDS `db.t3.micro` (ou `db.t4g.micro`), 20 Go. **Ne jamais créer de NAT Gateway.**
- La session dure 4 h ; à l'arrêt, les EC2 sont stoppées (pas supprimées). Sans Elastic IP, l'IP publique change à chaque redémarrage.

### 3.1 Réseau (VPC)

VPC → **Create VPC** → « VPC and more » : nom `mini-projet`, CIDR `10.0.0.0/16`, **2 AZ**, **2 sous-réseaux publics**, **2 sous-réseaux privés**, **NAT gateways : None**, VPC endpoints : None, DNS hostnames et DNS resolution cochés.

### 3.2 Groupes de sécurité (EC2 → Security Groups, dans le VPC `mini-projet-vpc`)

| Groupe | Règle entrante | Source |
|---|---|---|
| `sg-web` | HTTP 80 | `0.0.0.0/0` |
| `sg-web` | SSH 22 | **My IP** |
| `sg-db` | MySQL/Aurora 3306 | **le groupe `sg-web`** (sélectionner le groupe, pas une IP) |

Si votre IP change (autre Wi-Fi, 4G), le SSH est bloqué : modifier la règle SSH avec la nouvelle « My IP ».

### 3.3 Paire de clés

EC2 → Key pairs → **Create key pair** : nom `mini-projet-key`, RSA, `.pem`. Le fichier se télécharge **une seule fois** : le ranger **hors du dépôt** (par exemple `~/.ssh/`).

```powershell
# Windows (PowerShell) : restreindre l'accès, sinon SSH refuse la clé
icacls "$HOME\.ssh\mini-projet-key.pem" /inheritance:r
icacls "$HOME\.ssh\mini-projet-key.pem" /grant:r "$($env:USERNAME):(R)"
```
```bash
# Linux / macOS
chmod 400 ~/.ssh/mini-projet-key.pem
```

### 3.4 Base de données RDS

1. RDS → Subnet groups → **Create** : `db-subnet-group`, VPC `mini-projet-vpc`, les 2 AZ, **les 2 sous-réseaux privés**.
2. RDS → **Create database** → Standard create :

| Champ | Valeur |
|---|---|
| Engine | MySQL 8.0.x |
| Template | Free tier (ou Dev/Test) |
| DB instance identifier | `<IDENTIFIANT_RDS>` |
| Master username / password | `admin` / `<MOT_DE_PASSE_ADMIN>` (à noter) |
| Instance class | `db.t3.micro` (ou `db.t4g.micro`) |
| Storage | 20 Go, **autoscaling désactivé** |
| Compute resource | Don't connect to an EC2 compute resource |
| VPC / Subnet group | `mini-projet-vpc` / `db-subnet-group` |
| **Public access** | **No** |
| Security group | **`sg-db` uniquement** (retirer `default`) |
| Initial database name | `tasksdb` (Additional configuration) |
| Enhanced monitoring, Performance Insights | désactivés |
| Multi-AZ | Non |

3. Attendre le statut **Available** (~10 min), puis copier l'**Endpoint** (`<ENDPOINT_RDS>`, de la forme `<IDENTIFIANT_RDS>.xxxx.us-east-1.rds.amazonaws.com`).

### 3.5 Instance EC2

EC2 → **Launch instance** :

| Champ | Valeur |
|---|---|
| Name | `web-server` |
| AMI | **Ubuntu Server 22.04 LTS** (Canonical, pas une image Marketplace) |
| Instance type | `t2.micro` ou `t3.micro` |
| Key pair | `mini-projet-key` |
| Network | VPC `mini-projet-vpc`, **sous-réseau public**, Auto-assign public IP : Enable |
| Security group | existant : `sg-web` |
| Storage | 10 Go gp3 |

Ensuite : EC2 → Elastic IPs → **Allocate** → **Associate** avec `web-server`. Cette adresse est `<IP_PUBLIQUE>`.

### 3.6 Transférer le code sur l'EC2

Depuis la racine du dépôt sur votre PC (PowerShell ou bash) :

```bash
ssh -i ~/.ssh/mini-projet-key.pem ubuntu@<IP_PUBLIQUE> "mkdir -p ~/mini-projet-cloud"
scp -i ~/.ssh/mini-projet-key.pem -r app scripts db ubuntu@<IP_PUBLIQUE>:~/mini-projet-cloud/
```

Répondre `yes` à la question d'empreinte à la première connexion. Alternative : `git clone` du dépôt sur l'EC2 si le dépôt est accessible.

### 3.7 Se connecter et tester la liaison EC2 -> RDS

```bash
ssh -i ~/.ssh/mini-projet-key.pem ubuntu@<IP_PUBLIQUE>

# --- sur l'EC2 ---
sudo apt-get update && sudo apt-get install -y mysql-client netcat-openbsd
nc -zv -w 5 <ENDPOINT_RDS> 3306            # doit répondre "succeeded"
read -rsp "Mot de passe admin RDS : " MYSQL_PWD; echo; export MYSQL_PWD
mysql -h <ENDPOINT_RDS> -u admin -e "SELECT VERSION();"
```

Si `nc` expire : vérifier que la règle 3306 de `sg-db` a bien **`sg-web`** pour source, que l'EC2 porte `sg-web`, que RDS est dans le même VPC et en statut Available.

### 3.8 Migrer les données et créer l'utilisateur applicatif

Toujours sur l'EC2 (la variable `MYSQL_PWD` du pas précédent contient le mot de passe admin) :

```bash
# Import du dump (crée la base tasksdb si besoin)
mysql -h <ENDPOINT_RDS> -u admin < ~/mini-projet-cloud/db/tasksdb_dump.sql

# Utilisateur applicatif (moindre privilège : une seule base). Éviter ' et \ dans ce mot de passe.
read -rsp "Mot de passe de appuser : " APPUSER_PASSWORD; echo
mysql -h <ENDPOINT_RDS> -u admin -e "
CREATE USER IF NOT EXISTS 'appuser'@'%' IDENTIFIED BY '${APPUSER_PASSWORD}';
ALTER USER 'appuser'@'%' IDENTIFIED BY '${APPUSER_PASSWORD}';
GRANT ALL PRIVILEGES ON tasksdb.* TO 'appuser'@'%';
FLUSH PRIVILEGES;"

# Vérification avec appuser (doit afficher les 3 tâches)
MYSQL_PWD="$APPUSER_PASSWORD" mysql -h <ENDPOINT_RDS> -u appuser -e "SELECT * FROM tasksdb.tasks;"
unset MYSQL_PWD
```

### 3.9 Déployer l'application (même script que le local)

```bash
export DB_HOST=<ENDPOINT_RDS> DB_USER=appuser DB_PASSWORD="$APPUSER_PASSWORD" \
       ENV_NAME=AWS-EC2 DB_SSL=true APP_SRC="$HOME/mini-projet-cloud/app"
sudo --preserve-env=DB_HOST,DB_USER,DB_PASSWORD,ENV_NAME,DB_SSL,APP_SRC \
     bash ~/mini-projet-cloud/scripts/setup-web.sh
```

Le mot de passe passe par l'environnement et jamais par la ligne de commande. Le script se termine par `[OK] Nginx -> Node.js repond sur /health` et `[OK] Connexion a la base ...`. Si la session SSH a été fermée, refaire les `export` avant de relancer le script.

### 3.10 Tests

| # | Test | Commande | Résultat attendu |
|---|---|---|---|
| 1 | Application accessible | navigateur : `http://<IP_PUBLIQUE>` | page avec `AWS-EC2`, l'endpoint RDS et les 3 tâches |
| 2 | Services actifs (sur l'EC2) | `systemctl status webapp nginx --no-pager` | `active (running)` |
| 3 | EC2 -> RDS | `MYSQL_PWD=... mysql -h <ENDPOINT_RDS> -u appuser -e "SELECT 1"` | succès |
| 4 | RDS inaccessible depuis Internet | PowerShell sur le PC : `Test-NetConnection <ENDPOINT_RDS> -Port 3306` | `TcpTestSucceeded : False` |
| 5 | Ports exposés | `nmap -Pn -p 22,80,3306 <IP_PUBLIQUE>` | 80 open, 3306 closed/filtered |
| 6 | Pare-feu | retirer la règle HTTP de `sg-web`, rafraîchir la page, puis la remettre | page inaccessible, puis de nouveau OK |
| 7 | Persistance | ajouter une tâche sur le site, puis `SELECT * FROM tasksdb.tasks;` | la tâche est en base |
| 8 | Résilience | `sudo systemctl stop webapp` puis `start` | erreur 502 Nginx, puis retour à la normale |

### 3.11 Dépannage

| Symptôme | Cause probable | Solution |
|---|---|---|
| `Permission denied (publickey)` | mauvaise clé ou droits trop larges | `icacls` / `chmod 400`, utiliser la clé de la paire choisie au lancement de l'EC2 |
| SSH expire | votre IP a changé | modifier la règle SSH de `sg-web` |
| `nc` / `mysql` vers RDS expire | règle 3306 mal configurée, autre VPC, RDS pas encore Available | voir 3.7 |
| Page : HTTP 502 | l'application Node est arrêtée | `journalctl -u webapp -n 50`, `sudo systemctl restart webapp` |
| Page : « Erreur base de données » | mauvais mot de passe / endpoint, base injoignable | contrôler `/etc/webapp.env` (`sudo cat`), refaire le test 3 |
| Message `needs the server's RSA public key` | `DB_SSL=false` sur une base MySQL 8 | laisser `DB_SSL=true` |
| `apt` : `Could not get lock` | mises à jour automatiques au 1er démarrage | le script attend jusqu'à 5 min ; sinon patienter et relancer |

### 3.12 Coûts et nettoyage

Arrêter le lab quand on a fini. Ne supprimer les ressources qu'après la note ; l'Elastic IP est gratuite tant qu'elle est associée à une instance.

---

## Sécurité

- RDS dans des sous-réseaux privés, sans IP publique, accessible uniquement depuis `sg-web`.
- SSH limité à une seule IP. Seul le port 80 est ouvert à Internet.
- Utilisateur applicatif `appuser` limité à la base `tasksdb` (en local : uniquement depuis `192.168.56.%`).
- Node.js écoute sur `127.0.0.1` : seul Nginx est exposé. Requêtes SQL paramétrées, échappement HTML (XSS), connexion à la base chiffrée en TLS (`DB_SSL=true`).
- Secrets dans `/etc/webapp.env` (chmod 600), jamais dans le code ni sur la ligne de commande. Les clés `*.pem` sont exclues du dépôt par `.gitignore`.
- Le mot de passe par défaut des scripts est une valeur de **démonstration pour le local uniquement** : sur AWS, `setup-web.sh` exige un mot de passe explicite. En production : AWS Secrets Manager, certificat TLS vérifié (`rejectUnauthorized`), HTTPS.
