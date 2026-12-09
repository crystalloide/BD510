#!/usr/bin/env bash
# =============================================================================
# BD510 - Verification des prerequis du poste stagiaire
# (VM Ubuntu 24.04 sous Hyper-V ou Ubuntu 24.04 sous WSL2)
# Usage : ./scripts/check-prereqs.sh      -> code retour 0 si tout est OK
# =============================================================================
set -uo pipefail

BD510_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ok=0; warn=0; ko=0
pass() { printf '  [ OK ] %s\n' "$*"; ok=$((ok + 1)); }
attn() { printf '  [WARN] %s\n' "$*"; warn=$((warn + 1)); }
fail() { printf '  [ KO ] %s\n' "$*"; ko=$((ko + 1)); }

echo "=== BD510 - verification des prerequis ($(date '+%Y-%m-%d %H:%M')) ==="

# --- Systeme ----------------------------------------------------------------
if grep -q 'VERSION_ID="24.04"' /etc/os-release 2>/dev/null; then
  pass "Ubuntu 24.04 ($(grep PRETTY_NAME /etc/os-release | cut -d'"' -f2))"
else
  attn "Systeme non teste : $(grep PRETTY_NAME /etc/os-release 2>/dev/null | cut -d'"' -f2)"
fi
if grep -qi microsoft /proc/version 2>/dev/null; then
  ENV_KIND="WSL2"
  if [[ "$(ps -p 1 -o comm= 2>/dev/null)" == "systemd" ]]; then
    pass "WSL2 avec systemd actif"
  else
    fail "WSL2 sans systemd : ajoutez [boot] systemd=true dans /etc/wsl.conf puis 'wsl --shutdown'"
  fi
else
  ENV_KIND="VM"
  pass "Machine virtuelle / Linux natif"
fi

cpus=$(nproc)
if (( cpus >= 4 )); then pass "${cpus} vCPU"; else attn "${cpus} vCPU (4 recommandes)"; fi

mem_gib=$(awk '/MemTotal/ {printf "%d", $2/1024/1024 + 0.5}' /proc/meminfo)
if (( mem_gib >= 11 )); then pass "${mem_gib} Gio de RAM"
elif (( mem_gib >= 7 )); then attn "${mem_gib} Gio de RAM : profil reduit, liberez cass2 et cass3 en fin de HL4 (12 recommandes)"
else fail "${mem_gib} Gio de RAM : insuffisant (minimum 8, 12 recommandes)"; fi

avail_gb=$(df -BG --output=avail "${HOME}" | tail -1 | tr -dc '0-9')
if (( avail_gb >= 20 )); then pass "Disque : ${avail_gb} Go libres"
else fail "Disque : ${avail_gb} Go libres (20 Go minimum : images et donnees des 6 moteurs)"; fi

case "${BD510_HOME}" in
  /mnt/*) fail "Le projet est sur un disque Windows (${BD510_HOME}) : placez-le dans ~/BD510 (systeme de fichiers Linux)";;
  *) pass "Projet dans ${BD510_HOME}";;
esac

# --- Reglages noyau -----------------------------------------------------------
mmc=$(sysctl -n vm.max_map_count 2>/dev/null || echo 0)
if (( mmc >= 1048576 )); then pass "vm.max_map_count = ${mmc}"
else fail "vm.max_map_count = ${mmc} (1048576 requis par Elasticsearch et conseille pour Cassandra) -> HL00, etape 3"; fi

swp=$(sysctl -n vm.swappiness 2>/dev/null || echo 60)
if (( swp <= 1 )); then pass "vm.swappiness = ${swp}"; else attn "vm.swappiness = ${swp} (1 recommande)"; fi

swap_kb=$(awk '/SwapTotal/ {print $2}' /proc/meminfo)
if (( swap_kb == 0 )); then pass "Swap desactive"; else attn "Swap actif ($((swap_kb / 1024)) Mio) : a desactiver pour des bases de donnees"; fi

# --- Outils -------------------------------------------------------------------
for tool in curl jq git openssl python3; do
  if command -v "${tool}" >/dev/null 2>&1; then pass "${tool} present"; else fail "${tool} absent (sudo apt install -y ${tool})"; fi
done
if [[ -x "${BD510_HOME}/.venv/bin/python" ]] && "${BD510_HOME}/.venv/bin/python" -c 'import pymongo' 2>/dev/null; then
  pass "Environnement Python ~/BD510/.venv avec pymongo"
else
  attn "Environnement Python absent : python3 -m venv ~/BD510/.venv && ~/BD510/.venv/bin/pip install pymongo (HL3)"
fi

# --- Docker -------------------------------------------------------------------
if command -v docker >/dev/null 2>&1; then
  pass "Docker CLI $(docker version --format '{{.Client.Version}}' 2>/dev/null)"
  if docker info >/dev/null 2>&1; then
    pass "Moteur Docker $(docker version --format '{{.Server.Version}}' 2>/dev/null) accessible sans sudo"
  else
    fail "Moteur Docker inaccessible : 'sudo usermod -aG docker \$USER' puis reconnectez-vous"
  fi
  if docker compose version >/dev/null 2>&1; then pass "$(docker compose version)"; else fail "Plugin docker compose absent"; fi
else
  fail "Docker absent -> HL00, etape 4"
fi

# --- Fichier .env --------------------------------------------------------------
if [[ -f "${BD510_HOME}/docker/.env" ]]; then pass "docker/.env present ($(grep '^COMPOSE_PROFILES=' "${BD510_HOME}/docker/.env"))"
else attn "docker/.env absent : ./scripts/init-env.sh"; fi

# --- Ports --------------------------------------------------------------------
for port in 5432 6379 27017 9042 7474 7687 9200; do
  if ss -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${port}\$"; then
    if docker ps --format '{{.Names}} {{.Ports}}' 2>/dev/null | grep '^bd510-' | grep -q ":${port}->"; then pass "Port ${port} utilise par BD510"
    else fail "Port ${port} deja utilise par un autre programme"; fi
  else pass "Port ${port} libre"; fi
done

echo "=== Environnement ${ENV_KIND} : ${ok} OK, ${warn} avertissement(s), ${ko} erreur(s) ==="
(( ko == 0 ))
