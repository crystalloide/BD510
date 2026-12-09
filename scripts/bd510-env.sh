# shellcheck shell=bash
# =============================================================================
# BD510 - Variables et fonctions d'aide pour le shell (a "sourcer")
#   source ~/BD510/scripts/bd510-env.sh
# Fonctions (interactives dans un terminal, utilisables aussi dans un pipe) :
#   lab HL4 | liste | etat ...-> demarre les moteurs d'un hand-lab, arrete les autres (lab.sh)
#   bdc ARGS...               -> docker compose dans ~/BD510/docker
#   pg  [options psql]        -> psql sur la base bd510 (PostgreSQL)
#   rcli [commande]           -> redis-cli (Redis)
#   msh [options mongosh]     -> mongosh sur la base bd510 (MongoDB)
#   cql [1|2|3] [options]     -> cqlsh sur le noeud Cassandra 1, 2 ou 3
#   nt  [1|2|3] COMMANDE      -> nodetool sur le noeud Cassandra 1, 2 ou 3
#   cyp [requete]             -> cypher-shell (Neo4j)
#   es METHODE CHEMIN [opts]  -> API REST Elasticsearch (utilisateur elastic)
#   hsh [options]             -> hbase shell (HBase autonome, demo D4)
#   esbulk CHEMIN FICHIER     -> API _bulk (Content-Type x-ndjson)
#   bd510_passwords           -> affiche les mots de passe du .env
# =============================================================================
export BD510_HOME="${BD510_HOME:-${HOME}/BD510}"
export ES_URL="http://localhost:9200"

# Seuls les mots de passe sont exportes. Les versions et la memoire restent lues par
# docker compose dans docker/.env : une variable exportee dans le shell masquerait le fichier
# (priorite du shell). COMPOSE_PROFILES n'est plus utilise : lab.sh choisit les services.
unset COMPOSE_PROFILES POSTGRES_VERSION REDIS_VERSION MONGO_VERSION CASSANDRA_VERSION \
      NEO4J_VERSION ES_VERSION HBASE_VERSION BIND_IP CASSANDRA_HEAP CASSANDRA_MEM_LIMIT ES_HEAP ES_MEM_LIMIT
if [[ -f "${BD510_HOME}/docker/.env" ]]; then
  while IFS='=' read -r _k _v; do
    [[ "${_k}" =~ ^(PG|REDIS|MONGO|NEO4J|ELASTIC)_PASSWORD$ ]] && export "${_k}=${_v}"
  done < "${BD510_HOME}/docker/.env"
  unset _k _v
else
  echo "BD510 : ${BD510_HOME}/docker/.env absent -> lancez d'abord ./scripts/init-env.sh" >&2
fi

# -it dans un terminal, -i seulement quand l'entree ou la sortie est redirigee
_bd510_it() { if [[ -t 0 && -t 1 ]]; then echo "-it"; else echo "-i"; fi; }
_bd510_node() { if [[ "${1:-}" =~ ^[1-3]$ ]]; then echo "$1"; else echo 1; fi; }

lab()  { "${BD510_HOME}/scripts/lab.sh" "$@"; }
bdc()  { (cd "${BD510_HOME}/docker" && docker compose "$@"); }
pg()   { docker exec "$(_bd510_it)" bd510-postgres psql -U bd510 -d bd510 "$@"; }
rcli() { docker exec "$(_bd510_it)" bd510-redis redis-cli "$@"; }
msh()  { docker exec "$(_bd510_it)" bd510-mongo mongosh --quiet -u bd510 -p "${MONGO_PASSWORD}" \
           --authenticationDatabase admin bd510 "$@"; }
cql()  {
  local n; n="$(_bd510_node "${1:-}")"
  [[ "${1:-}" =~ ^[1-3]$ ]] && shift
  docker exec "$(_bd510_it)" "bd510-cass${n}" cqlsh "$@"
}
nt()   {
  local n; n="$(_bd510_node "${1:-}")"
  [[ "${1:-}" =~ ^[1-3]$ ]] && shift
  docker exec "bd510-cass${n}" nodetool "$@"
}
cyp()  { docker exec "$(_bd510_it)" bd510-neo4j cypher-shell -u neo4j -p "${NEO4J_PASSWORD}" "$@"; }
hsh()  { docker exec "$(_bd510_it)" bd510-hbase hbase shell "$@"; }

es() {
  local method="$1" path="$2"
  shift 2
  curl -sS -u "elastic:${ELASTIC_PASSWORD}" -X "${method}" \
       -H 'Content-Type: application/json' "${ES_URL}${path}" "$@"
  echo
}

esbulk() {
  local path="$1" file="$2"
  curl -sS -u "elastic:${ELASTIC_PASSWORD}" -X POST \
       -H 'Content-Type: application/x-ndjson' "${ES_URL}${path}" --data-binary "@${file}"
  echo
}

bd510_passwords() {
  grep -E '^(PG|REDIS|MONGO|NEO4J|ELASTIC)_PASSWORD=' "${BD510_HOME}/docker/.env"
}

# Raccourci : se placer dans le dossier docker pour les commandes "docker compose"
alias bd510='cd "${BD510_HOME}/docker"'
