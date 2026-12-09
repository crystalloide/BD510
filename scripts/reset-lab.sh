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

profiles=()
for p in postgres redis mongo cassandra neo4j elasticsearch mongo-rs hbase; do profiles+=(--profile "${p}"); done
docker compose "${profiles[@]}" down -v --remove-orphans
if [[ "${1:-}" == "--all" ]]; then
  rm -f "${BD510_HOME}/docker/.env"
  echo "docker/.env supprime : relancez ./scripts/init-env.sh"
fi
echo "Environnement reinitialise. Redemarrage d'un lab : ~/BD510/scripts/lab.sh HL1"
