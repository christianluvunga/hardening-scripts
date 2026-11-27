#!/usr/bin/env bash
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "Usage: $0 <utilisateur_admin>" >&2
  exit 1
fi

ADMIN_USER="$1"
APP_DB_USER="app_user"
APP_DB_NAME="appdb"
LOG_FILE="/var/log/harden-$(date +%Y%m%d-%H%M%S).log"

log() {
  local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
  echo "$msg"
  echo "$msg" | sudo tee -a "$LOG_FILE" > /dev/null
}

restart_sshd_safely() {
  sudo sshd -t
  sudo systemctl restart ssh
}

log "Debut du durcissement pour l'utilisateur ${ADMIN_USER}"

AUTH_KEYS="/home/${ADMIN_USER}/.ssh/authorized_keys"
if [ ! -s "$AUTH_KEYS" ]; then
  log "ERREUR : aucune cle SSH trouvee dans ${AUTH_KEYS}."
  log "Deployez une cle fonctionnelle et testez-la avant de relancer ce script."
  exit 1
fi
log "Cle SSH presente pour ${ADMIN_USER}, poursuite"

log "Mise a jour des paquets"
sudo apt update && sudo apt -y upgrade

log "Durcissement SSH (base, sans forcer la MFA pour l'instant)"
SSHD_DROPIN="/etc/ssh/sshd_config.d/00-durcissement.conf"
if [ ! -f "$SSHD_DROPIN" ]; then
  sudo tee "$SSHD_DROPIN" > /dev/null <<EOF2
PasswordAuthentication no
PermitRootLogin no
AllowUsers ${ADMIN_USER}
KbdInteractiveAuthentication yes
EOF2
  log "Fichier ${SSHD_DROPIN} cree"
else
  log "Config SSH de base deja presente, inchangee"
fi
restart_sshd_safely

log "Installation du module MFA"
sudo apt -y install libpam-google-authenticator
PAM_LINE="auth required pam_google_authenticator.so"
if ! grep -qF "$PAM_LINE" /etc/pam.d/sshd; then
  echo "$PAM_LINE" | sudo tee -a /etc/pam.d/sshd > /dev/null
  log "Ligne PAM MFA ajoutee"
else
  log "Ligne PAM MFA deja presente"
fi

GA_SECRET="/home/${ADMIN_USER}/.google_authenticator"
MFA_ENFORCE_DROPIN="/etc/ssh/sshd_config.d/01-mfa-enforce.conf"
if [ -f "$GA_SECRET" ]; then
  if [ ! -f "$MFA_ENFORCE_DROPIN" ]; then
    echo "AuthenticationMethods publickey,keyboard-interactive" | sudo tee "$MFA_ENFORCE_DROPIN" > /dev/null
    restart_sshd_safely
    log "Secret MFA detecte pour ${ADMIN_USER} : double authentification desormais obligatoire"
  else
    log "Application de la MFA deja en place"
  fi
else
  log "ATTENTION : aucun secret MFA trouve pour ${ADMIN_USER} (${GA_SECRET} absent)."
  log "La MFA N'EST PAS encore obligatoire. Executez 'google-authenticator' puis relancez ce script pour l'activer."
fi

log "Configuration du pare-feu"
if sudo ufw status | grep -Eq '^22(/tcp)?[[:space:]]'; then
  log "Une regle existe deja pour le port 22 (SSH) : aucune regle generique ajoutee, pour ne pas elargir l'acces"
else
  sudo ufw allow OpenSSH
  log "Regle OpenSSH ajoutee (aucune regle pour le port 22 au prealable)"
fi
if sudo ufw status | grep -q "Status: inactive"; then
  sudo ufw default deny incoming
  sudo ufw default allow outgoing
  sudo ufw --force enable
  log "Pare-feu active avec politique par defaut (deny incoming)"
else
  log "Pare-feu deja actif : regles existantes conservees"
fi

log "Installation de fail2ban"
sudo apt -y install fail2ban
sudo systemctl enable --now fail2ban

if command -v mariadb >/dev/null 2>&1; then
  log "Durcissement MariaDB"
  MARIADB_CONF="/etc/mysql/mariadb.conf.d/99-bind-local.cnf"
  if [ ! -f "$MARIADB_CONF" ]; then
    sudo tee "$MARIADB_CONF" > /dev/null <<EOF3
[mysqld]
bind-address = 127.0.0.1
EOF3
    sudo systemctl restart mariadb
    log "MariaDB configure en ecoute locale"
  else
    log "Configuration MariaDB deja presente"
  fi

  read -r -s -p "Mot de passe pour ${APP_DB_USER} (saisi localement, jamais stocke) : " APP_DB_PASSWORD
  echo
  APP_DB_PASSWORD_ESCAPED="${APP_DB_PASSWORD//\'/\'\'}"
  sudo mariadb <<SQL
CREATE DATABASE IF NOT EXISTS ${APP_DB_NAME};
CREATE USER IF NOT EXISTS '${APP_DB_USER}'@'localhost' IDENTIFIED BY '${APP_DB_PASSWORD_ESCAPED}';
ALTER USER IF EXISTS '${APP_DB_USER}'@'localhost' IDENTIFIED BY '${APP_DB_PASSWORD_ESCAPED}';
GRANT SELECT, INSERT, UPDATE, DELETE ON ${APP_DB_NAME}.* TO '${APP_DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL
  log "Compte applicatif ${APP_DB_USER} verifie/cree avec droits minimum"
else
  log "MariaDB non installe, etape ignoree"
fi

log "Verification finale"
sudo ufw status verbose | sudo tee -a "$LOG_FILE"
sudo ss -tulpn | grep -E ':22|:3306' || true
command -v lynis >/dev/null 2>&1 && sudo lynis audit system --quick | sudo tee -a "$LOG_FILE" > /dev/null || log "Lynis non installe"

log "Durcissement termine. Journal complet : ${LOG_FILE}"
