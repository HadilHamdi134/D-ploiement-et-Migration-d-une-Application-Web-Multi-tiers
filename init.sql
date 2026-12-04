CREATE DATABASE IF NOT EXISTS projet;
USE projet;
CREATE TABLE IF NOT EXISTS etudiants (id INT PRIMARY KEY AUTO_INCREMENT, nom VARCHAR(50));
INSERT INTO etudiants (nom) VALUES ('Hadil'), ('Asma'), ('Wejdene');
