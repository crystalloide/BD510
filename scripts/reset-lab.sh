#!/usr/bin/env bash
# =============================================================================
# BD510 - Remise a zero complete de l'environnement
#   - arrete et supprime tous les conteneurs et volumes (donnees des 6 moteurs)
#   - option --all : supprime aussi docker/.env (nouveaux mots de passe ensuite)
# =============================================================================
set -euo pipefail

BD510_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${BD510_HOME}/docker"

read -r -p "Supprimer TOUTES les donnees des moteurs BD510 ? (oui/non) " answer
[[ "${answer}" == "oui" ]] || { echo "Abandon."; exit 1; }

docker compose --profile cassandra3 --profile j2 --profile rs down -v --remove-orphans
if [[ "${1:-}" == "--all" ]]; then
  rm -f "${BD510_HOME}/docker/.env"
  echo "docker/.env supprime : relancez ./scripts/init-env.sh"
fi
echo "Environnement reinitialise. Redemarrage : cd ~/BD510/docker && docker compose up -d"
