
#!/bin/bash

# Mise à jour des paquets
sudo apt-get update -y

# Installation de Nginx
sudo apt-get install nginx -y

# Activation du serveur
sudo systemctl enable nginx
sudo systemctl start nginx

# Copie de l'application
sudo cp -r /vagrant/app/* /var/www/html/

echo "Installation terminee !"


sudo apt-get install -y python3-venv python3-pip
python3 -m venv /home/vagrant/venv
/home/vagrant/venv/bin/pip install -r /vagrant/app/requirements.txt
