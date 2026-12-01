# Mini-projet Virtualisation et Cloud Computing : migration d'une application web vers AWS

Migration d'une application web (Node.js + Nginx + MySQL) d'un environnement local virtualisé (VirtualBox + Vagrant) vers AWS (VPC, EC2, RDS MySQL, Security Groups).

Cours : Virtualisation et Cloud Computing, Proposition 1.

## Description

L'application est une petite liste de tâches. Elle affiche les tâches stockées dans MySQL, permet d'en ajouter, et indique l'environnement (LOCAL ou AWS) ainsi que l'adresse de la base de données. Une route `/health` permet de vérifier son état.

Le même script `scripts/setup-web.sh` déploie l'application en local et sur AWS : seules les variables changent (adresse de la base, nom de l'environnement).

## Architecture

**Local (Partie 1)**

```
PC hôte
 └─ VirtualBox
     ├─ VM "web" 192.168.56.10 : Nginx (80) -> Node.js (3000)
     └─ VM "db"  192.168.56.11 : MySQL (3306)
     (réseau privé host-only entre les deux VM)
```

**AWS (Partie 2)**

```
Internet
   | HTTP 80
[Internet Gateway]
   |
VPC 10.0.0.0/16
 ├─ Subnet PUBLIC : EC2 "web-server" (Nginx + Node.js)  <- sg-web
 └─ Subnets PRIVÉS : RDS MySQL "mini-projet-db"         <- sg-db (3306 seulement depuis sg-web)
```

Schéma de migration complet : voir `docs/`.

## Correspondance local / AWS

| Local | AWS |
|---|---|
| VirtualBox | EC2 |
| VM web | Instance EC2 |
| VM db avec MySQL | RDS MySQL |
| Réseau host-only 192.168.56.0/24 | VPC + sous-réseaux |
| Aucun pare-feu | Security Groups |
| Vagrantfile + scripts | Console AWS + même script Bash |
| Dossier partagé /vagrant | GitHub / scp |

## Structure du dépôt

```
mini-projet-cloud/
├── Vagrantfile
├── app/        (server.js, package.json)
├── db/         (schema.sql, tasksdb_dump.sql)
├── scripts/    (setup-db.sh, setup-web.sh)
├── docs/       (rapport, schémas, captures)
└── README.md
```

## Prérequis

**Partie locale**
- PC avec 8 Go de RAM minimum et 15 Go d'espace disque
- Virtualisation (VT-x / AMD-V) activée dans le BIOS
- [VirtualBox](https://www.virtualbox.org), [Vagrant](https://developer.hashicorp.com/vagrant/install), [Git](https://git-scm.com)

**Partie AWS**
- Compte AWS Academy (Learner Lab), région us-east-1
- Terminal avec SSH
- Paire de clés `mini-projet-key.pem` (jamais versionnée sur GitHub)

## Lancer l'environnement local

```bash
git clone https://github.com/TON_COMPTE/mini-projet-cloud.git
cd mini-projet-cloud
vagrant up        # crée et configure les 2 VM (10 à 20 min la 1re fois)
vagrant status    # les 2 VM doivent être "running"
```

Ouvrir ensuite http://localhost:8080 : la page affiche l'environnement LOCAL et les 3 tâches.

Commandes utiles :

```bash
vagrant ssh web                 # se connecter à la VM web
vagrant ssh db                  # se connecter à la VM base de données
vagrant halt                    # éteindre les VM
vagrant reload --provision      # relancer la configuration
vagrant destroy -f              # tout supprimer
```

Export de la base pour la migration (depuis la VM db) :

```bash
sudo mysqldump --databases tasksdb --single-transaction --no-tablespaces > /vagrant/db/tasksdb_dump.sql
```

## Déployer sur AWS

Ressources à créer au préalable dans la console AWS : VPC `mini-projet` (2 sous-réseaux publics, 2 privés, sans NAT Gateway), Security Groups `sg-web` et `sg-db`, paire de clés, base RDS MySQL `mini-projet-db` (accès public : non, `sg-db`), instance EC2 Ubuntu 22.04 `web-server` (sous-réseau public, `sg-web`, Elastic IP).

Sur l'EC2 :

```bash
ssh -i mini-projet-key.pem ubuntu@IP_PUBLIQUE

# 1. Récupérer le code
sudo apt-get update -y && sudo apt-get install -y git mysql-client
git clone https://github.com/TON_COMPTE/mini-projet-cloud.git
cd mini-projet-cloud

# 2. Tester la liaison EC2 -> RDS
mysql -h ENDPOINT_RDS -u admin -p -e "SELECT VERSION();"

# 3. Importer les données
mysql -h ENDPOINT_RDS -u admin -p < db/tasksdb_dump.sql

# 4. Créer l'utilisateur applicatif (moindre privilège)
mysql -h ENDPOINT_RDS -u admin -p -e "
CREATE USER 'appuser'@'%' IDENTIFIED BY 'MOT_DE_PASSE';
GRANT ALL PRIVILEGES ON tasksdb.* TO 'appuser'@'%';
FLUSH PRIVILEGES;"

# 5. Lancer le même script que le local, avec d'autres variables
sudo env DB_HOST=ENDPOINT_RDS DB_USER=appuser DB_PASSWORD=MOT_DE_PASSE \
  ENV_NAME=AWS-EC2 APP_SRC=$(pwd)/app bash scripts/setup-web.sh
```

Ouvrir ensuite http://IP_PUBLIQUE : la page affiche « Environnement : AWS-EC2 », l'endpoint RDS et les tâches migrées.

## Sécurité

- Base RDS en sous-réseau privé, sans accès public
- `sg-db` n'autorise le port 3306 que depuis `sg-web`
- SSH limité à une IP et par clé (`.pem` jamais versionné)
- Utilisateur applicatif à droits limités (moindre privilège)
- Secrets dans `/etc/webapp.env` (`chmod 600`), jamais dans le code

## Tests

Les 8 tests de connectivité et de sécurité, avec captures d'écran, sont décrits dans le rapport (`docs/`).

## Équipe

- Hadil Hamdi : partie locale, rapport (local, migration, comparaison)
- Wejden Saghroun : partie AWS, tests et sécurité, démo
