# harden.sh

Script Bash de durcissement d'un serveur Ubuntu/Debian, écrit dans le cadre de ma formation
pratique d'analyste en cybersécurité (Master 2 ERIS, ORT Toulouse), puis retravaillé pour
viser une qualité de production.

## Ce qu'il fait

- **SSH** : désactive l'authentification par mot de passe et la connexion root, restreint
  l'accès à un utilisateur nommé, teste la configuration (`sshd -t`) avant tout redémarrage
  du service pour ne jamais risquer un verrouillage.
- **MFA** : installe le module PAM Google Authenticator et rend la double authentification
  SSH obligatoire **seulement** une fois qu'un secret MFA existe réellement pour
  l'utilisateur - jamais avant, pour ne pas se retrouver bloqué dehors.
- **Pare-feu (UFW)** : active une politique par défaut « tout refuser en entrée », sans
  jamais réinitialiser ni dupliquer une règle déjà en place sur le port 22.
- **Fail2ban** : installé et activé contre les tentatives de connexion répétées.
- **MariaDB** (si présent) : passe en écoute locale uniquement, crée un compte applicatif
  dédié aux droits minimaux (`SELECT`/`INSERT`/`UPDATE`/`DELETE`, jamais `GRANT`/`DROP`),
  avec un mot de passe demandé de façon interactive (`read -s`) et jamais stocké en clair
  dans le script.
- **Journalisation** : chaque étape est horodatée et écrite à la fois à l'écran et dans un
  fichier de log dans `/var/log/`.

## Principes suivis

- **Idempotent** : peut être relancé plusieurs fois sans dupliquer ni élargir une
  configuration déjà en place (vérifié par plusieurs exécutions successives).
- **Sûr par construction** : aucune étape destructrice (pas de `reset` du pare-feu), chaque
  changement à risque de verrouillage est précédé d'une vérification.
- **Aucun secret en dur** : tous les mots de passe sont saisis au clavier au moment de
  l'exécution, jamais écrits dans le script ni dans l'historique Git.
- **Paramétrable** : le nom de l'utilisateur admin est un argument, jamais codé en dur.

## Utilisation

```bash
./harden.sh <utilisateur_admin>
```

## Limites assumées

Script pensé pour un petit serveur Ubuntu/Debian de labo ou de faible envergure ; il ne
remplace pas un outil de gestion de configuration pour un parc de machines plus large.

## Et pour plusieurs machines ?

Voir [`ansible/`](./ansible) : un playbook Ansible qui reprend les mêmes principes de
durcissement, mais applicable de façon cohérente et idempotente à plusieurs serveurs à la
fois, avec un compte de service dédié compatible MFA et une attention particulière à ne
jamais écraser une configuration SSH existante.
