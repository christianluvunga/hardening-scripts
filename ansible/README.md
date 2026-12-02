# Playbook Ansible - durcissement automatisé

Playbook Ansible qui reprend et automatise le durcissement manuel de `harden.sh`
(voir le README principal), pour appliquer les mêmes règles à plusieurs serveurs
de façon cohérente plutôt qu'à la main, un par un.

## Ce qu'il fait

- Mises à jour système (`apt update && apt upgrade`)
- Installation des paquets de sécurité : `ufw`, `fail2ban`, `auditd`,
  `unattended-upgrades`, `libpam-pwquality`
- Politique de mots de passe (longueur minimale) via `lineinfile`, jamais via un
  remplacement complet de fichier
- Activation de fail2ban
- Désactivation conditionnelle d'un service inutile (`service_facts` + `when`,
  pour ne jamais échouer si le service n'existe pas sur la machine ciblée)
- Configuration SSH complémentaire, écrite dans un fichier **séparé** de toute
  configuration SSH existante (voir plus bas pourquoi c'est important)
- Pare-feu UFW, dans l'ordre qui ne coupe jamais l'accès : autoriser SSH →
  refuser par défaut → activer
- Durcissement sysctl (anti-spoofing, ASLR, etc.)

## Prérequis : un compte de service, pas le compte admin habituel

Si le ou les serveurs ciblés ont une double authentification (MFA/TOTP) sur SSH,
Ansible ne peut pas saisir de code à chaque connexion. La solution n'est pas de
désactiver la MFA, mais de créer un compte de service dédié :

```bash
sudo adduser --disabled-password --gecos "" ansible
echo "ansible ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/ansible
```

Puis déposer une clé SSH dédiée (jamais la clé personnelle de l'administrateur)
dans `/home/ansible/.ssh/authorized_keys`, avec les bonnes permissions sur
**toute la chaîne de dossiers** (`/home/ansible` inclus, pas seulement `.ssh` —
un oubli classique qui produit un `Permission denied` silencieux côté SSH).

Si une règle `AllowUsers` restreint déjà les comptes autorisés à se connecter,
il faut y ajouter `ansible`. Et pour dispenser spécifiquement ce compte de la
MFA sans l'enlever aux comptes humains :

```
Match User ansible
    AuthenticationMethods publickey
```

## Un incident évité par `--check --diff`

Une première version de la tâche "Configuration SSH durcie" ciblait, avec le
module `ansible.builtin.copy`, le même fichier que celui où étaient déjà
déclarés `AllowUsers` et les réglages MFA. Un `copy` avec `content:` remplace
**tout** le fichier visé : l'appliquer aurait silencieusement supprimé ces deux
protections. Le mode simulation (`--check --diff`, voir plus bas) a révélé le
problème avant toute application réelle — corrigé en ciblant un nouveau fichier
(`05-ansible-complement.conf`), qui ne contredit rien grâce à la règle de
`sshd_config.d` : pour une directive donnée, la **première** valeur lue (par
ordre alphabétique des fichiers) l'emporte.

C'est l'argument central en faveur de systématiser `--check --diff` avant toute
application réelle, surtout sur des machines déjà en production.

## Utilisation

```bash
cp inventaire.ini.example inventaire.ini   # puis adapte les valeurs
ansible -i inventaire.ini serveurs -m ping            # test de connectivité
ansible-playbook -i inventaire.ini durcissement.yml --check --diff   # simulation
ansible-playbook -i inventaire.ini durcissement.yml                  # application réelle
ansible-playbook -i inventaire.ini durcissement.yml                  # 2e passage : changed=0 attendu (idempotence)
```

## Passer à plusieurs dizaines/centaines de machines

Créer ce compte de service à la main ne passe pas à l'échelle. Les approches
courantes en entreprise :

- l'intégrer dans une image de VM "dorée" ou l'injecter via `cloud-init`, pour
  que chaque nouvelle machine naisse déjà prête ;
- automatiser le bootstrap lui-même en un playbook joué une seule fois avec un
  compte admin déjà existant (mot de passe, `--ask-pass`) ;
- un inventaire dynamique plutôt qu'un fichier `.ini` statique ;
- le modèle `ansible-pull` pour les très grandes flottes.

## Pour aller plus loin

- [`devsec.hardening`](https://github.com/dev-sec/ansible-collection-hardening) :
  collection de rôles de durcissement prêts à l'emploi
- [`ansible-lockdown`](https://github.com/ansible-lockdown) : rôles qui
  appliquent directement les CIS Benchmarks
- `ansible-vault` : chiffre les mots de passe et secrets utilisés par les
  playbooks
- `ansible-lint` : vérifie la qualité des playbooks

## Contexte

Écrit dans le cadre de ma formation pratique d'analyste en cybersécurité
(Master 2 ERIS, ORT Toulouse), en complément direct de `harden.sh` à la racine
de ce dépôt.
