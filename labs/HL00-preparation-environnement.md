## BD510 – HL00 : préparation du poste stagiaire

> **Formation BD510 – Les fondamentaux du NoSQL**
> Projet / dépôt GitHub : **BD510** – Versions : PostgreSQL 19, Redis 8.12, MongoDB 9.0, Cassandra 5.0, Neo4j 2026.10, Elasticsearch 9.5.7 – Docker Engine 29.x, Ubuntu 24.04 LTS
> Durée : 45 min, **à faire avant la formation** (TP00)

## Objectifs

- Disposer d'un Ubuntu 24.04 opérationnel : **VM Hyper-V** (option A) ou **WSL2** (option B).
- Appliquer les réglages système recommandés pour des bases de données (mémoire virtuelle, swap).
- Installer **Docker Engine** et **Docker Compose** depuis le dépôt officiel Docker.
- Cloner le projet **`~/BD510`**, générer les secrets, télécharger les images et démarrer les moteurs du jour 1.

## Dimensionnement

| Ressource | Minimum | Recommandé | Remarque |
|---|---|---|---|
| vCPU | 2 | **4** | 6 moteurs, dont Cassandra en 3 nœuds |
| RAM | 8 Go | **12 Go** (16 Go confortable) | à 8 Go, les nœuds Cassandra 2 et 3 sont retirés en fin de HL4 |
| Disque libre | 20 Go | **40 Go** | images Docker (~6 Go) et volumes de données |
| Réseau | accès Internet | – | `download.docker.com`, Docker Hub, `docker.elastic.co`, `github.com` |

> Toutes les commandes sont à exécuter **dans le terminal Ubuntu** (VM ou WSL), sauf mention « PowerShell ».

---

## Étape 1 – Obtenir un Ubuntu 24.04

**Option A – VM Hyper-V** : génération 2, **12 288 Mo de mémoire fixe** (décochez « mémoire dynamique »), 4 processeurs virtuels, disque de 60 Go, ISO Ubuntu 24.04 LTS Desktop (le navigateur de la VM sert aux interfaces web de Neo4j). Après l'installation :

```bash
sudo apt update && sudo apt full-upgrade -y
sudo reboot
```

**Option B – WSL2**, dans **PowerShell (administrateur)** :

```powershell
wsl --install -d Ubuntu-24.04
```

Créez `%USERPROFILE%\.wslconfig` :

```ini
[wsl2]
memory=12GB
processors=4
swap=0
kernelCommandLine = "sysctl.vm.max_map_count=1048576"
```

Dans Ubuntu, activez **systemd** (indispensable pour le service Docker), puis redémarrez WSL depuis PowerShell avec `wsl --shutdown` :

```bash
sudo tee /etc/wsl.conf > /dev/null <<'EOF'
[boot]
systemd=true

[interop]
appendWindowsPath=false
EOF
```

> **WSL** : travaillez toujours dans `~/BD510` (système de fichiers Linux), **jamais** sous `/mnt/c/...`. Si Docker Desktop est installé, désactivez son intégration WSL pour *Ubuntu-24.04*.

---

## Étape 2 – Paquets de base

```bash
sudo apt update
sudo apt install -y ca-certificates curl gnupg jq git openssl python3 python3-venv tzdata iproute2
sudo timedatectl set-timezone Europe/Paris
```

---

## Étape 3 – Réglages système pour les bases de données

Elasticsearch refuse de démarrer si `vm.max_map_count` est trop bas, et Cassandra le recommande aussi. Le swap dégrade fortement les JVM (Cassandra, Neo4j, Elasticsearch).

```bash
sudo tee /etc/sysctl.d/99-bd510.conf > /dev/null <<'EOF'
# BD510 - reglages recommandes pour les hotes de bases de donnees
vm.max_map_count = 1048576
vm.swappiness = 1
EOF
sudo sysctl --system | grep -E "max_map_count|swappiness"
```

Option A (VM) uniquement, désactivez le swap :

```bash
sudo swapoff -a
sudo sed -i.bak -E 's@^([^#].*[[:space:]]swap[[:space:]].*)$@# \1@' /etc/fstab
free -h | grep -i swap
```

Résultat attendu : `vm.max_map_count = 1048576`, `vm.swappiness = 1`, `Swap: 0B 0B 0B`.

---

## Étape 4 – Docker Engine (dépôt officiel)

```bash
for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
  sudo apt remove -y "$pkg" 2>/dev/null
done
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
sudo tee /etc/apt/sources.list.d/docker.sources > /dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
EOF
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker "$USER"
newgrp docker
```

Journalisation avec rotation (pilote `local`), puis vérification :

```bash
sudo tee /etc/docker/daemon.json > /dev/null <<'EOF'
{ "log-driver": "local", "log-opts": { "max-size": "20m", "max-file": "5" } }
EOF
sudo systemctl enable --now docker && sudo systemctl restart docker
docker version --format 'Client {{.Client.Version}} / Moteur {{.Server.Version}}'
docker run --rm hello-world | head -3
```

---

## Étape 5 – Projet BD510

```bash
rm -Rf ~/BD510
git clone https://github.com/crystalloide/BD510.git ~/BD510
cd ~/BD510
find . \( -name '*.sh' -o -name '*.py' \) -exec chmod +x {} +
python3 -m venv ~/BD510/.venv && ~/BD510/.venv/bin/pip install --quiet pymongo
./scripts/init-env.sh            # génère docker/.env : versions, mots de passe, mémoire
./scripts/check-prereqs.sh       # tout doit être [ OK ] (les [WARN] sont tolérés)
echo 'source ~/BD510/scripts/bd510-env.sh' >> ~/.bashrc && source ~/.bashrc
```

---

## Étape 6 – Télécharger les images et démarrer le jour 1

Le téléchargement (~6 Go) se fait **avant** la formation :

```bash
cd ~/BD510/docker
docker compose --profile cassandra3 --profile j2 --profile rs pull
docker compose up -d          # profil du jour 1 : postgres, redis, mongo, cass1, cass2, cass3
```

Les trois nœuds Cassandra démarrent l'un après l'autre (3 à 5 minutes au total). Suivez l'avancement :

```bash
watch -n 5 'docker compose ps --format "table {{.Name}}\t{{.Status}}"'
```

Résultat attendu : six conteneurs `(healthy)`. Vérification rapide de chaque moteur :

```bash
pg -c 'SELECT * FROM comptes;'
rcli PING
msh --eval 'db.runCommand({ping: 1})'
nt status | grep -E '^(UN|DN)'
```

Résultat attendu : 2 comptes (Alice, Bob), `PONG`, `{ ok: 1 }`, trois lignes `UN` (Up / Normal).

## Dépannage

| Symptôme | Cause / solution |
|---|---|
| `cass2` ou `cass3` reste `starting` | normal pendant 1 à 2 minutes par nœud ; sinon `docker logs bd510-cass2 | tail -20` (mémoire insuffisante : fermez les autres applications) |
| `bd510-elasticsearch` redémarre en boucle (jour 2) | `vm.max_map_count` trop bas : étape 3 |
| `permission denied ... docker.sock` | `newgrp docker` ou fermez et rouvrez la session |
| Fonctions `pg`, `rcli`, `msh` inconnues | `source ~/BD510/scripts/bd510-env.sh` |
