#!/usr/bin/env bash
# =============================================================================
# BD510 - Demarrer uniquement les moteurs du hand-lab en cours
#   Les moteurs inutiles au lab sont arretes ; leurs donnees restent dans les
#   volumes Docker et reviennent au prochain demarrage.
#
# Usage : lab.sh HL1 | HL2 | HL3 | HL4 | HL5 | HL7a | HL7b | HL8 | HL9 | D1 ... D5
#         lab.sh liste              moteurs et limite memoire de chaque lab
#         lab.sh etat               conteneurs BD510 demarres et memoire utilisee
#         lab.sh ajoute SERVICE...  demarre des services sans arreter les autres
#         lab.sh stop               arrete tous les conteneurs BD510 (donnees conservees)
#         lab.sh cassandra-solo     ramene l'anneau Cassandra a cass1 seul (fin de HL4)
#         lab.sh telecharge         telecharge les images et construit celle de HBase (HL00)
#         lab.sh verifie            demarre et teste chaque moteur l'un apres l'autre (HL00)
# Raccourci apres "source ~/BD510/scripts/bd510-env.sh" : lab HL4
# =============================================================================
set -euo pipefail

BD510_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCKER_DIR="${BD510_HOME}/docker"
ENV_FILE="${DOCKER_DIR}/.env"
PROJECT=bd510
WAIT_TIMEOUT=900          # secondes : l'anneau Cassandra de HL4 demande 3 a 5 min

# Un profil Compose par moteur : tous sont actives ici, seuls les services cites demarrent
PROFILE_ARGS=()
for p in postgres redis mongo cassandra neo4j elasticsearch mongo-rs hbase; do PROFILE_ARGS+=(--profile "${p}"); done

declare -A LAB=(
  [HL1]="postgres"
  [HL2]="redis"
  [HL3]="mongo"
  [HL4]="cass1 cass2 cass3"
  [HL5]="mongo-rs1 mongo-rs2 mongo-rs3"
  [HL7A]="redis mongo cass1"
  [HL7B]="neo4j elasticsearch"
  [HL8]="cass1"
  [HL9]="mongo cass1 elasticsearch"
  [HL10]=""
  [D1]="mongo"
  [D2]="mongo"
  [D3]="mongo-rs1 mongo-rs2 mongo-rs3"
  [D4]="hbase"
  [D5]="redis mongo cass1 neo4j elasticsearch"
)
ORDER=(HL1 HL2 HL3 HL4 HL5 HL7A HL7B HL8 HL9 HL10 D1 D2 D3 D4 D5)
SERVICES="postgres redis mongo cass1 cass2 cass3 neo4j elasticsearch mongo-rs1 mongo-rs2 mongo-rs3 hbase"

usage() { sed -n '7,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

[[ -f "${ENV_FILE}" ]] || { echo "${ENV_FILE} absent : lancez d'abord ~/BD510/scripts/init-env.sh"; exit 1; }
unset COMPOSE_PROFILES
if grep -q '^COMPOSE_PROFILES=' "${ENV_FILE}"; then      # .env genere par une version precedente
  sed -i '/^COMPOSE_PROFILES=/d; /^# Profils actifs/d' "${ENV_FILE}"
  echo ">> docker/.env : ancienne variable COMPOSE_PROFILES retiree (remplacee par lab.sh)"
fi

dc()         { (cd "${DOCKER_DIR}" && docker compose "${PROFILE_ARGS[@]}" "$@"); }
env_val()    { grep -E "^$1=" "${ENV_FILE}" | cut -d= -f2; }
has()        { [[ " $1 " == *" $2 "* ]]; }
exists()     { docker container inspect "$1" > /dev/null 2>&1; }
is_running() { [[ "$(docker container inspect -f '{{.State.Running}}' "$1" 2> /dev/null)" == "true" ]]; }
ip_of()      { docker container inspect -f '{{with index .NetworkSettings.Networks "bd510"}}{{.IPAddress}}{{end}}' "$1" 2> /dev/null || true; }
running_services() {
  docker ps --filter "label=com.docker.compose.project=${PROJECT}" \
            --format '{{.Label "com.docker.compose.service"}}' | sort | paste -sd' ' -
}

# --- Memoire : limites mem_limit du docker-compose.yml ------------------------------------
mib() { local v="${1,,}"; case "${v}" in *g) echo $(( ${v%g} * 1024 ));; *m) echo "${v%m}";; *) echo 0;; esac; }
svc_mib() {
  case "$1" in
    postgres) echo 256;;  redis) echo 384;;  mongo) echo 768;;  neo4j|hbase) echo 1024;;  mongo-rs*) echo 512;;
    cass*) mib "$(env_val CASSANDRA_MEM_LIMIT)";;
    elasticsearch) mib "$(env_val ES_MEM_LIMIT)";;
    *) echo 0;;
  esac
}
total_go() {
  local t=0 s
  for s in $1; do t=$(( t + $(svc_mib "${s}") )); done
  awk -v t="${t}" 'BEGIN { printf "%.2f Go", t / 1024 }' | sed -E 's/\.?0+ Go$/ Go/' | tr . ,
}

# --- Demarrage avec attente de l'etat healthy (un second essai si un moteur a redemarre) --
start_services() {
  local essai
  for essai in 1 2; do
    if dc up -d --wait --wait-timeout "${WAIT_TIMEOUT}" "$@"; then return 0; fi
    echo ">> Demarrage incomplet (essai ${essai}/2) : un moteur a pu redemarrer pendant son initialisation."
    sleep 10
  done
  echo ">> ECHEC du demarrage de : $*"
  echo ">> Diagnostic : docker logs bd510-<service> 2>&1 | tail -30   (HL00, section Depannage)"
  return 1
}

show_state() {
  local ids
  ids="$(docker ps -q --filter "label=com.docker.compose.project=${PROJECT}")"
  if [[ -z "${ids}" ]]; then echo ">> Aucun conteneur BD510 demarre."; return 0; fi
  docker ps --filter "label=com.docker.compose.project=${PROJECT}" --format 'table {{.Names}}\t{{.Status}}'
  # shellcheck disable=SC2086
  docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}' ${ids}
}

# --- Cassandra : etat de l'anneau vu par cass1 ("UN 172.18.0.3", "DN 172.18.0.5"...) -----
ring() { { docker exec bd510-cass1 nodetool status 2> /dev/null || true; } | awk '/^[UD][NLJM] / { print $1, $2 }'; }
ring_size() { local r; r="$(ring)"; if [[ -z "${r}" ]]; then echo 0; else wc -l <<< "${r}"; fi; }

# Ramene l'anneau a cass1 seul : decommission des noeuds vivants (leurs donnees sont
# transferees), retrait force des noeuds absents, suppression des conteneurs et volumes
# de cass2 et cass3 (le prochain HL4 repart de noeuds neufs).
cassandra_solo() {
  local n ip self etat r
  is_running bd510-cass1 || start_services cass1
  self="$(ip_of bd510-cass1)"
  for n in 3 2; do
    is_running "bd510-cass${n}" || continue
    ip="$(ip_of "bd510-cass${n}")"
    r="$(ring)"
    if grep -qx "UN ${ip}" <<< "${r}"; then
      echo ">> Cassandra : decommission de cass${n} (transfert de ses donnees, environ 1 min)"
      docker exec "bd510-cass${n}" nodetool decommission --force \
        || echo ">> decommission de cass${n} impossible : retrait force ci-dessous"
    fi
  done
  dc rm -sf cass2 cass3 > /dev/null 2>&1 || true
  docker volume rm "${PROJECT}_cass2data" "${PROJECT}_cass3data" > /dev/null 2>&1 || true
  while read -r etat ip; do
    [[ -z "${ip}" || "${ip}" == "${self}" ]] && continue
    echo ">> Cassandra : retrait force du noeud absent ${ip} (${etat}, nodetool assassinate)"
    docker exec bd510-cass1 nodetool assassinate "${ip}" || true
  done <<< "$(ring)"
  echo ">> Anneau Cassandra (attendu : une seule ligne UN) :"
  ring
}

init_replica_set() {
  dc up -d mongo-rs-init > /dev/null
  docker wait bd510-mongo-rs-init > /dev/null
  docker logs bd510-mongo-rs-init 2>&1 | tail -1
}

switch_lab() {
  local id wanted="${LAB[$1]}" running to_stop="" s
  id="${1/HL7A/HL7a}"; id="${id/HL7B/HL7b}"
  running="$(running_services)"

  # Un lab qui n'utilise que cass1 sort d'abord cass2 et cass3 de l'anneau de HL4
  if has "${wanted}" cass1 && ! has "${wanted}" cass2 \
     && { has "${running}" cass2 || has "${running}" cass3; }; then
    echo ">> ${id} utilise Cassandra sur un seul noeud : l'anneau de HL4 est ramene a cass1."
    cassandra_solo
    running="$(running_services)"
  fi

  for s in ${running}; do has "${wanted}" "${s}" || to_stop+=" ${s}"; done
  if [[ -n "${to_stop}" ]]; then
    echo ">> Arret des moteurs inutiles a ${id} (donnees conservees) :${to_stop}"
    # shellcheck disable=SC2086
    dc stop ${to_stop}
  fi
  if [[ -z "${wanted}" ]]; then echo ">> ${id} : aucun moteur necessaire."; return 0; fi

  echo ">> ${id} : demarrage de ${wanted} (limite memoire $(total_go "${wanted}"))"
  if has "${wanted}" hbase \
     && ! docker image inspect "bd510/hbase:$(env_val HBASE_VERSION || true)" > /dev/null 2>&1 \
     && ! docker image inspect "bd510/hbase:2.6.7" > /dev/null 2>&1; then
    echo ">> Premiere fois : construction de l'image HBase depuis la distribution Apache (1 a 3 min)..."
  fi
  if has "${wanted}" cass2; then
    start_services cass1
    if ! exists bd510-cass2 && ! exists bd510-cass3; then
      if (( $(ring_size) > 1 )); then cassandra_solo; fi   # anciens noeuds encore connus de cass1
    elif (( $(ring_size) == 1 )); then
      # conteneurs de noeuds deja sortis de l'anneau : on repart de noeuds neufs
      dc rm -sf cass2 cass3 > /dev/null 2>&1 || true
      docker volume rm "${PROJECT}_cass2data" "${PROJECT}_cass3data" > /dev/null 2>&1 || true
    fi
    echo ">> Les noeuds cass2 puis cass3 rejoignent l'anneau l'un apres l'autre (3 a 5 min)..."
  fi
  # shellcheck disable=SC2086
  start_services ${wanted}
  if has "${wanted}" cass1 && ! has "${wanted}" cass2 && (( $(ring_size) > 1 )); then
    cassandra_solo
  fi
  if has "${wanted}" mongo-rs1; then init_replica_set; fi
  show_state
}

list_labs() {
  local id s nom
  printf '%-6s %-42s %s\n' "Lab" "Moteurs demarres" "Limite memoire"
  for id in "${ORDER[@]}"; do
    s="${LAB[${id}]}"; nom="${id/HL7A/HL7a}"; nom="${nom/HL7B/HL7b}"
    if [[ -n "${s}" ]]; then printf '%-6s %-42s %s\n' "${nom}" "${s}" "$(total_go "${s}")"
    else printf '%-6s %-42s %s\n' "${nom}" "(aucun)" "-"; fi
  done
}

stop_all() {
  local r
  r="$(running_services)"
  # shellcheck disable=SC2086
  if [[ -n "${r}" ]]; then dc stop ${r}; fi
  echo ">> Tous les conteneurs BD510 sont arretes (donnees conservees)."
}

add_services() {
  local s
  (( $# )) || { echo "Usage : lab.sh ajoute SERVICE... (services : ${SERVICES})"; exit 1; }
  for s in "$@"; do has "${SERVICES}" "${s}" || { echo "Service inconnu : ${s} (services : ${SERVICES})"; exit 1; }; done
  start_services "$@"
  show_state
}

# --- Verification de chaque moteur, l'un apres l'autre (HL00) ------------------------------
v_pg()    { docker exec bd510-postgres psql -U bd510 -d bd510 -tAc 'SHOW server_version'; }
v_redis() { docker exec bd510-redis redis-cli INFO server | awk -F: '/^redis_version/ { print $2 }'; }
v_mongo() { docker exec bd510-mongo mongosh --quiet -u bd510 -p "$(env_val MONGO_PASSWORD)" \
              --authenticationDatabase admin --eval 'db.version()'; }
v_cass()  { docker exec bd510-cass1 nodetool version | awk '{ print $2 }'; }
v_neo4j() { docker exec bd510-neo4j cypher-shell -u neo4j -p "$(env_val NEO4J_PASSWORD)" --format plain \
              'CALL dbms.components() YIELD versions RETURN versions[0]' | tail -1; }
v_es()    { curl -s -u "elastic:$(env_val ELASTIC_PASSWORD)" http://localhost:9200 | jq -r .version.number; }
v_rs()    { docker exec bd510-mongo-rs1 mongosh --quiet --eval 'rs.status().members.length + " membres"'; }
v_hbase() { docker exec bd510-hbase hbase version 2> /dev/null | awk '/^HBase [0-9]/ { print $2; exit }'; }

verify_all() {
  local etape lab nom fn v out prev="" ko=0 bilan=""
  for etape in "HL1 PostgreSQL v_pg" "HL2 Redis v_redis" "HL3 MongoDB v_mongo" "HL8 Cassandra v_cass" \
               "HL7B Neo4j v_neo4j" "HL7B Elasticsearch v_es" "HL5 Replica-set v_rs" "D4 HBase v_hbase"; do
    read -r lab nom fn <<< "${etape}"
    if [[ "${lab}" != "${prev}" ]]; then
      echo; echo "=== lab ${lab} ==="
      if ! switch_lab "${lab}"; then
        bilan+="$(printf '  [ KO ] %-14s demarrage impossible' "${nom}")"$'\n'; ko=$(( ko + 1 )); prev="${lab}"; continue
      fi
    fi
    prev="${lab}"
    v=""
    if out="$("${fn}" 2> /dev/null)"; then v="$(tr -d '\r"' <<< "${out}" | head -1)"; fi
    if [[ "${v}" =~ ^[0-9] ]]; then bilan+="$(printf '  [ OK ] %-14s %s' "${nom}" "${v}")"$'\n'
    else bilan+="$(printf '  [ KO ] %-14s pas de reponse' "${nom}")"$'\n'; ko=$(( ko + 1 )); fi
  done
  stop_all > /dev/null
  echo; echo "=== Bilan (tous les moteurs sont de nouveau arretes) ==="
  printf '%s' "${bilan}"
  (( ko == 0 ))
}

cmd="${1:-}"
shift || true
case "${cmd,,}" in
  ""|-h|--help|aide) usage ;;
  liste)             list_labs ;;
  etat)              show_state ;;
  stop|arret)        stop_all ;;
  ajoute)            add_services "$@" ;;
  cassandra-solo)    cassandra_solo ;;
  telecharge)        dc pull --ignore-buildable && dc build hbase ;;
  verifie)           verify_all ;;
  *)
    id="${cmd^^}"
    if [[ ! -v "LAB[${id}]" ]]; then echo "Lab inconnu : ${cmd}"; echo; usage; exit 1; fi
    switch_lab "${id}"
    ;;
esac
