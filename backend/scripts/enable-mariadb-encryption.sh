#!/bin/bash
# Chiffrement au repos de MariaDB (XAMPP, macOS) pour ZakFit — cahier des charges p. 25.
# À lancer une seule fois avec sudo :  sudo bash backend/scripts/enable-mariadb-encryption.sh
# Puis redémarrer MariaDB depuis XAMPP.
#
# Ce que fait le script :
#  1. crée une clé AES-256 hors du dépôt, lisible seulement par le compte système de MariaDB (_mysql) ;
#     une clé déjà présente n'est jamais remplacée (la remplacer rendrait les données illisibles) ;
#  2. sauvegarde my.cnf, puis ajoute le plugin file_key_management et le chiffrement des tables,
#     du journal de reprise (redo log) et des fichiers temporaires, sous la section [mysqld].
set -euo pipefail

XAMPP=/Applications/XAMPP/xamppfiles
CNF="$XAMPP/etc/my.cnf"
KEY_DIR="$XAMPP/etc/zakfit-keys"
KEY_FILE="$KEY_DIR/keys.txt"
MARKER="# ZakFit : chiffrement au repos"

if [ "$(id -u)" -ne 0 ]; then
  echo "À lancer avec sudo : sudo bash $0" >&2
  exit 1
fi
[ -f "$CNF" ] || { echo "my.cnf introuvable : $CNF" >&2; exit 1; }
[ -f "$XAMPP/lib/mysql/plugin/file_key_management.so" ] || { echo "Plugin file_key_management absent" >&2; exit 1; }

# 1. Clé
mkdir -p "$KEY_DIR"
if [ -f "$KEY_FILE" ]; then
  echo "Clé déjà présente, conservée : $KEY_FILE"
else
  ( umask 077; printf '1;%s\n' "$(openssl rand -hex 32)" > "$KEY_FILE" )
  echo "Clé créée : $KEY_FILE"
fi
chown -R _mysql:_mysql "$KEY_DIR"
chmod 700 "$KEY_DIR"
chmod 600 "$KEY_FILE"

# 2. Configuration
if grep -q "$MARKER" "$CNF"; then
  echo "my.cnf contient déjà la configuration, rien à ajouter."
else
  BACKUP="$CNF.avant-chiffrement-$(date +%Y%m%d-%H%M%S)"
  cp -p "$CNF" "$BACKUP"
  echo "Sauvegarde de my.cnf : $BACKUP"
  BLOCK="$MARKER (cahier p. 25)
plugin_load_add = file_key_management
file_key_management_filename = $KEY_FILE
file_key_management_encryption_algorithm = AES_CBC
innodb_encrypt_tables = ON
innodb_encrypt_log = ON
innodb_encryption_threads = 4
encrypt_tmp_files = ON"
  BLOCK="$BLOCK" awk '{ print } /^\[mysqld\]/ && !done { print ENVIRON["BLOCK"]; done = 1 }' "$BACKUP" > "$CNF"
  echo "Configuration ajoutée sous [mysqld]."
fi

echo
echo "Étapes suivantes :"
echo "  1. Redémarrer MariaDB dans XAMPP (Stop puis Start)."
echo "  2. Sauvegarder une copie de la clé dans un endroit sûr (gestionnaire de mots de passe) :"
echo "     sans elle, les données chiffrées sont perdues."
