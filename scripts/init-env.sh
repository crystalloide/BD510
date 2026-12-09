#!/usr/bin/env bash
# =============================================================================
# BD510 - Generation du fichier docker/.env (versions, mots de passe, memoire)
# Usage : ./scripts/init-env.sh           (ne touche pas a un .env existant)
#         ./scripts/init-env.sh --force   (regenere : uniquement apres reset-lab.sh)
# =============================================================================
set -euo pipefail

BD510_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${BD510_HOME}/docker/.env"

if [[ -f "${ENV_FILE}" && "${1:-}" != "--force" ]]; then
  echo "Le fichier ${ENV_FILE} existe deja : rien a faire (option --force pour le regenerer)."
  exit 0
fi

secret() { openssl rand -hex "$1"; }   # caracteres [0-9a-f] uniquement : aucun souci de quoting

# Dimensionnement memoire selon la RAM disponible. Les moteurs demarrent lab par lab
# (scripts/lab.sh) : 4 Go au plus en meme temps (HL9 : mongo + cass1 + elasticsearch).
mem_gib=$(awk '/MemTotal/ {printf "%d", $2/1024/1024 + 0.5}' /proc/meminfo)
if (( mem_gib >= 7 )); then
  ES_HEAP=1g;    ES_MEM=2g;     PROFILE="standard (8 Go et plus)"
else
  ES_HEAP=768m;  ES_MEM=1536m;  PROFILE="reduit (moins de 8 Go)"
fi

umask 077
cat > "${ENV_FILE}" <<EOF
# =============================================================================
# BD510 - fichier .env genere le $(date '+%Y-%m-%d %H:%M') par scripts/init-env.sh
# NE PAS COMMITER (contient des secrets) - il est exclu par .gitignore
# =============================================================================
# Versions des images (figer le correctif exact la veille de la session)
POSTGRES_VERSION=19
REDIS_VERSION=8.12
MONGO_VERSION=9.0
CASSANDRA_VERSION=5.0
NEO4J_VERSION=2026.10-community
ES_VERSION=9.5.7
HBASE_VERSION=2.6.7        # image construite localement (docker/hbase), demo D4

# Adresse d'ecoute des ports publies : 127.0.0.1 = poste local uniquement
BIND_IP=127.0.0.1

# Memoire - profil ${PROFILE} (RAM detectee : ${mem_gib} Gio)
CASSANDRA_HEAP=512M
CASSANDRA_MEM_LIMIT=1280m
ES_HEAP=${ES_HEAP}
ES_MEM_LIMIT=${ES_MEM}

# Mots de passe (hexadecimaux, sans caractere special)
PG_PASSWORD=$(secret 12)
REDIS_PASSWORD=$(secret 12)
MONGO_PASSWORD=$(secret 12)
NEO4J_PASSWORD=$(secret 12)
ELASTIC_PASSWORD=$(secret 12)
EOF

echo "Fichier ${ENV_FILE} cree (profil memoire ${PROFILE})."
