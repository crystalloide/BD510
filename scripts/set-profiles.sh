#!/usr/bin/env bash
# =============================================================================
# BD510 - Choix des profils Docker Compose actifs (variable COMPOSE_PROFILES)
# Usage : ./scripts/set-profiles.sh cassandra3          (jour 1)
#         ./scripts/set-profiles.sh cassandra3,j2       (jour 2, 12 Go et plus)
#         ./scripts/set-profiles.sh j2                  (jour 2, poste a 8 Go)
#         ./scripts/set-profiles.sh +rs                 (ajoute un profil aux profils actifs)
#         ./scripts/set-profiles.sh -rs                 (retire un profil des profils actifs)
# Puis : cd ~/BD510/docker && docker compose up -d
# =============================================================================
set -euo pipefail

BD510_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${BD510_HOME}/docker/.env"
profiles="${1:-}"

[[ -f "${ENV_FILE}" ]] || { echo "${ENV_FILE} absent : lancez ./scripts/init-env.sh"; exit 1; }
current="$(grep '^COMPOSE_PROFILES=' "${ENV_FILE}" | cut -d= -f2)"
case "${profiles}" in
  +*) profiles="$(printf '%s\n' ${current//,/ } "${profiles#+}" | awk 'NF && !vu[$0]++' | paste -sd, -)" ;;
  -*) profiles="$(printf '%s\n' ${current//,/ } | { grep -vx -- "${profiles#-}" || true; } | paste -sd, -)" ;;
esac
if [[ ! "${profiles}" =~ ^((cassandra3|j2|rs)(,(cassandra3|j2|rs))*)?$ ]]; then
  echo "Profils inconnus : '${profiles}' (valeurs possibles : cassandra3, j2, rs, separees par des virgules)"
  exit 1
fi
sed -i -E "s/^COMPOSE_PROFILES=.*/COMPOSE_PROFILES=${profiles}/" "${ENV_FILE}"
grep '^COMPOSE_PROFILES=' "${ENV_FILE}"
if [[ -n "${COMPOSE_PROFILES+x}" ]]; then
  echo "ATTENTION : COMPOSE_PROFILES='${COMPOSE_PROFILES}' est exportee dans votre shell et masque docker/.env."
  echo "            Lancez d'abord : unset COMPOSE_PROFILES   (ou : source ~/BD510/scripts/bd510-env.sh)"
fi
echo "Appliquez avec : cd ${BD510_HOME}/docker && docker compose up -d"
