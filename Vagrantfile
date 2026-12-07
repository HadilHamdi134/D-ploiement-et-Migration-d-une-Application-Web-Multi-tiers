# -*- mode: ruby -*-
# vi: set ft=ruby :

# 2 VM : "db" (MySQL) puis "web" (Nginx + Node.js), reseau prive host-only 192.168.56.0/24
Vagrant.configure("2") do |config|
  config.vm.box = "ubuntu/jammy64"   # Ubuntu 22.04
  config.vm.box_check_update = false

  # VM base de donnees (definie en premier : elle demarre avant la web)
  config.vm.define "db" do |db|
    db.vm.hostname = "db-server"
    db.vm.network "private_network", ip: "192.168.56.11"
    db.vm.provider "virtualbox" do |vb|
      vb.name = "db-server"
      vb.memory = 1024
      vb.cpus = 1
      vb.customize ["modifyvm", :id, "--uartmode1", "disconnected"]  # evite le fichier ubuntu-*-console.log
    end
    db.vm.provision "shell", path: "scripts/setup-db.sh"
  end

  # VM serveur web
  config.vm.define "web" do |web|
    web.vm.hostname = "web-server"
    web.vm.network "private_network", ip: "192.168.56.10"
    # http://localhost:8080 sur le PC -> port 80 de la VM web
    web.vm.network "forwarded_port", guest: 80, host: 8080, host_ip: "127.0.0.1", auto_correct: true
    web.vm.provider "virtualbox" do |vb|
      vb.name = "web-server"
      vb.memory = 1024
      vb.cpus = 1
      vb.customize ["modifyvm", :id, "--uartmode1", "disconnected"]
    end
    # Meme script que sur AWS : seules les variables changent
    web.vm.provision "shell", path: "scripts/setup-web.sh",
      env: {
        "DB_HOST"  => "192.168.56.11",
        "ENV_NAME" => "LOCAL-VirtualBox"
      }
  end
end
