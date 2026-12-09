#!/usr/bin/env bash
# =============================================================================
# BD510 - Chargement du jeu de donnees HL7 (50 clients, 300 commandes)
# Usage : ./scripts/load-hl7.sh                       -> les 5 moteurs
#         ./scripts/load-hl7.sh redis mongo cassandra  -> HL7a
#         ./scripts/load-hl7.sh neo4j elasticsearch    -> HL7b
# Rechargement idempotent : le script peut etre relance sans doublon.
# =============================================================================
set -euo pipefail

BD510_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BD510_HOME
# shellcheck disable=SC1091
source "${BD510_HOME}/scripts/bd510-env.sh"
DATA="${BD510_HOME}/data"
CONV="python3 ${BD510_HOME}/scripts/csv2json.py"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

engines=("$@")
(( ${#engines[@]} )) || engines=(redis mongo cassandra neo4j elasticsearch)

need() { docker ps --format '{{.Names}}' | grep -qx "$1" || { echo "Conteneur $1 arrete : lancez d'abord 'lab HL7a' (redis, mongo, cassandra) ou 'lab HL7b' (neo4j, elasticsearch)"; exit 1; }; }

load_redis() {
  need bd510-redis
  echo "Redis : FLUSHDB (les cles des hand-labs precedents sont supprimees)"
  docker exec bd510-redis redis-cli FLUSHDB > /dev/null
  ${CONV} redis-clients "${DATA}/clients.csv" | docker exec -i bd510-redis redis-cli --pipe
  ${CONV} redis-commandes "${DATA}/commandes_hl7.csv" | docker exec -i bd510-redis redis-cli --pipe
}

load_mongo() {
  need bd510-mongo
  local auth=(--username bd510 --password "${MONGO_PASSWORD}" --authenticationDatabase admin --db bd510 --drop --quiet)
  ${CONV} mongo "${DATA}/clients.csv" --id client_id | docker exec -i bd510-mongo mongoimport "${auth[@]}" --collection clients
  ${CONV} mongo "${DATA}/commandes_hl7.csv" --id commande_id | docker exec -i bd510-mongo mongoimport "${auth[@]}" --collection commandes
  echo "MongoDB : $(msh --eval 'db.clients.countDocuments() + " clients, " + db.commandes.countDocuments() + " commandes"' < /dev/null)"
}

load_cassandra() {
  need bd510-cass1
  docker exec -i bd510-cass1 cqlsh -e "
    CREATE KEYSPACE IF NOT EXISTS bd510
      WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 1};
    CREATE TABLE IF NOT EXISTS bd510.clients (
      client_id int PRIMARY KEY, prenom text, nom text, ville text, email text, segment text);
    CREATE TABLE IF NOT EXISTS bd510.commandes_par_client (
      client_id int, date date, commande_id int, produit text, categorie text,
      quantite int, prix_unitaire double, montant double, statut text,
      PRIMARY KEY ((client_id), date, commande_id))
      WITH CLUSTERING ORDER BY (date DESC, commande_id ASC);
    COPY bd510.clients (client_id, prenom, nom, ville, email, segment)
      FROM '/data/import/clients.csv' WITH HEADER = true;
    COPY bd510.commandes_par_client (commande_id, client_id, date, produit, categorie, quantite, prix_unitaire, montant, statut)
      FROM '/data/import/commandes_hl7.csv' WITH HEADER = true;"
}

load_neo4j() {
  need bd510-neo4j
  docker exec -i bd510-neo4j cypher-shell -u neo4j -p "${NEO4J_PASSWORD}" <<'CYPHER'
CREATE CONSTRAINT client_id IF NOT EXISTS FOR (c:Client) REQUIRE c.id IS UNIQUE;
CREATE CONSTRAINT commande_id IF NOT EXISTS FOR (o:Commande) REQUIRE o.id IS UNIQUE;
CREATE CONSTRAINT produit_nom IF NOT EXISTS FOR (p:Produit) REQUIRE p.nom IS UNIQUE;
LOAD CSV WITH HEADERS FROM 'file:///clients.csv' AS l
MERGE (c:Client {id: toInteger(l.client_id)})
SET c.prenom = l.prenom, c.nom = l.nom, c.ville = l.ville, c.email = l.email, c.segment = l.segment;
LOAD CSV WITH HEADERS FROM 'file:///commandes_hl7.csv' AS l
MATCH (c:Client {id: toInteger(l.client_id)})
MERGE (p:Produit {nom: l.produit}) SET p.categorie = l.categorie
MERGE (o:Commande {id: toInteger(l.commande_id)})
SET o.date = date(l.date), o.quantite = toInteger(l.quantite), o.montant = toFloat(l.montant), o.statut = l.statut
MERGE (c)-[:A_PASSE]->(o)
MERGE (o)-[:CONTIENT]->(p);
MATCH (n) RETURN labels(n)[0] AS etiquette, count(*) AS noeuds ORDER BY etiquette;
CYPHER
}

load_elasticsearch() {
  need bd510-elasticsearch
  es DELETE /clients > /dev/null
  es DELETE /commandes > /dev/null
  es PUT /clients -d '{
    "settings": {"number_of_shards": 1, "number_of_replicas": 0},
    "mappings": {"properties": {
      "client_id": {"type": "integer"},
      "prenom": {"type": "text", "fields": {"keyword": {"type": "keyword"}}},
      "nom":    {"type": "text", "fields": {"keyword": {"type": "keyword"}}},
      "ville":  {"type": "text", "analyzer": "french", "fields": {"keyword": {"type": "keyword"}}},
      "email":  {"type": "keyword"},
      "segment": {"type": "keyword"}}}}' > /dev/null
  es PUT /commandes -d '{
    "settings": {"number_of_shards": 1, "number_of_replicas": 0},
    "mappings": {"properties": {
      "commande_id": {"type": "integer"}, "client_id": {"type": "integer"},
      "date": {"type": "date"},
      "produit": {"type": "text", "analyzer": "french", "fields": {"keyword": {"type": "keyword"}}},
      "categorie": {"type": "keyword"}, "quantite": {"type": "integer"},
      "prix_unitaire": {"type": "double"}, "montant": {"type": "double"},
      "statut": {"type": "keyword"}}}}' > /dev/null
  ${CONV} es-bulk "${DATA}/clients.csv" --index clients --id client_id > "${TMP}/clients.ndjson"
  ${CONV} es-bulk "${DATA}/commandes_hl7.csv" --index commandes --id commande_id > "${TMP}/commandes.ndjson"
  esbulk '/_bulk?refresh=true&filter_path=errors' "${TMP}/clients.ndjson"
  esbulk '/_bulk?refresh=true&filter_path=errors' "${TMP}/commandes.ndjson"
  echo "Elasticsearch : $(es GET '/clients/_count?filter_path=count') clients, $(es GET '/commandes/_count?filter_path=count') commandes"
}

for e in "${engines[@]}"; do
  echo "=== ${e} ==="
  case "${e}" in
    redis) load_redis ;;
    mongo) load_mongo ;;
    cassandra) load_cassandra ;;
    neo4j) load_neo4j ;;
    elasticsearch) load_elasticsearch ;;
    *) echo "Moteur inconnu : ${e} (redis, mongo, cassandra, neo4j, elasticsearch)"; exit 1 ;;
  esac
done
echo "Chargement HL7 termine."
