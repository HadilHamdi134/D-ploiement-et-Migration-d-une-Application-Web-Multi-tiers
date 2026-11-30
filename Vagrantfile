
Vagrant.configure("2") do |config|

  config.vm.box = "ubuntu/jammy64"

  ["MV1", "MV2", "MV3"].each_with_index do |n, i|

    config.vm.define n do |m|

      m.vm.hostname = n

      # Adresse IP privée
      m.vm.network "private_network", ip: "192.168.56.#{11 + i}"

      # Redirection des ports
      m.vm.network "forwarded_port",
        guest: 5000,
        host: 5001 + i

      # Configuration VirtualBox
      m.vm.provider "virtualbox" do |vb|
        vb.name = n
        vb.memory = 512
        vb.cpus = 1
      end

      # Installation des dépendances
      m.vm.provision "shell", path: "scripts/install.sh"

    end
  end

end
