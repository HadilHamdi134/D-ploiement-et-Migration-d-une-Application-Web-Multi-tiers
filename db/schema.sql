SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS tasks (
  id INT AUTO_INCREMENT PRIMARY KEY,
  title VARCHAR(255) NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) DEFAULT CHARSET = utf8mb4;

-- Donnees initiales inserees UNE SEULE FOIS : on peut relancer le provisioning
-- (vagrant provision) sans dupliquer les 3 lignes.
INSERT INTO tasks (title)
SELECT t.title FROM (
  SELECT 'Installer VirtualBox et Vagrant' AS title
  UNION ALL SELECT 'Créer la VM locale'
  UNION ALL SELECT 'Migrer vers AWS'
) AS t
WHERE NOT EXISTS (SELECT 1 FROM tasks);
