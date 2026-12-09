# shellcheck shell=bash
# =============================================================================
# BD510 - Variables et fonctions d'aide pour le shell (a "sourcer")
#   source ~/BD510/scripts/bd510-env.sh
# =============================================================================
export BD510_HOME="${BD510_HOME:-${HOME}/BD510}"
export ES_URL="http://localhost:9200"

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

_bd510_node() { if [[ "${1:-}" =~ ^[1-3]$ ]]; then echo "$1"; else echo 1; fi; }

# Execution Docker universelle (VM Ubuntu, WSL2, terminal interactif ou pipe)
_bd510_exec() {
  local container="$1"
  shift

  # Cas 1 : Entree ou sortie redirigee (ex: cat script.sql | pg, ou pg > out.txt)
  if [[ ! -t 0 || ! -t 1 ]]; then
    docker exec -i "${container}" "$@"
    return $?
  fi

  # Cas 2 : WSL2 utilisant docker.exe Windows (incompatibilite TTY PTY Linux <-> Windows)
  if [[ -n "${WSL_DISTRO_NAME:-}" ]] && [[ "$(command -v docker)" == *.exe ]]; then
    docker exec -i "${container}" "$@"
    return $?
  fi

  # Cas 3 : Terminal interactif standard (VM Ubuntu ou WSL2 avec Docker Linux)
  docker exec -it "${container}" "$@"
}

lab()  { "${BD510_HOME}/scripts/lab.sh" "$@"; }
bdc()  { (cd "${BD510_HOME}/docker" && docker compose "$@"); }
pg()   { _bd510_exec bd510-postgres psql -U bd510 -d bd510 "$@"; }
rcli() { _bd510_exec bd510-redis redis-cli "$@"; }
msh()  { _bd510_exec bd510-mongo mongosh --quiet -u bd510 -p "${MONGO_PASSWORD}" \
           --authenticationDatabase admin bd510 "$@"; }
cql()  {
  local n; n="$(_bd510_node "${1:-}")"
  [[ "${1:-}" =~ ^[1-3]$ ]] && shift
  _bd510_exec "bd510-cass${n}" cqlsh "$@"
}
nt()   {
  local n; n="$(_bd510_node "${1:-}")"
  [[ "${1:-}" =~ ^[1-3]$ ]] && shift
  docker exec "bd510-cass${n}" nodetool "$@"
}
cyp()  { _bd510_exec bd510-neo4j cypher-shell -u neo4j -p "${NEO4J_PASSWORD}" "$@"; }
hsh()  { _bd510_exec bd510-hbase hbase shell "$@"; }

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

alias bd510='cd "${BD510_HOME}/docker"'
