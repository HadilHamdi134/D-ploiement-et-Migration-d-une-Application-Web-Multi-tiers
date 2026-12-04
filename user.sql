CREATE USER IF NOT EXISTS 'appuser'@'localhost' IDENTIFIED BY 'AppPass2026';
GRANT ALL PRIVILEGES ON projet.* TO 'appuser'@'localhost';
FLUSH PRIVILEGES;
