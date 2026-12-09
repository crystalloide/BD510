## BD510 – HL9 : importer des données en masse

> **Chapitre 4 – Mise en œuvre** (diapositives 94 à 96 et 99 du support v1.1)
> Prérequis : keyspace `bd510` créé en HL7a – Démarrage : `lab HL9` (MongoDB, Cassandra sur `cass1`, Elasticsearch) – Durée : **30 min**
> Source : `data/commandes.csv`, **10 000 commandes** (une ligne par commande et par produit).

## Objectifs

- Choisir, pour chaque moteur, le **modèle cible et la clé** avant de charger.
- Utiliser le **chargeur en masse natif** de chaque moteur : `mongoimport`, `cqlsh COPY`, API `_bulk`.
- **Vérifier** chaque import : comptage, requête type, temps de chargement.

```bash
head -3 ~/BD510/data/commandes.csv
```

---

## Démarrage (1 à 2 min, à lancer avant la partie A)

```bash
lab HL9
```

Résultat attendu : `bd510-mongo`, `bd510-cass1` et `bd510-elasticsearch` *(healthy)*. Les moteurs d'un hand-lab précédent sont arrêtés ; leurs données restent dans les volumes Docker.

---

## Partie A – Choisir le modèle et la clé (4 min)

Complétez avant de charger :

| Moteur | Cible | Clé | Requête type à servir |
|---|---|---|---|
| MongoDB | collection `commandes_import` | `_id` ? | commandes d'un client |
| Cassandra | table `bd510.commandes_import` | clé primaire ? | commande par identifiant |
| Elasticsearch | index `commandes_import` | `_id` ? | recherche d'un produit, chiffre d'affaires par catégorie |

---

## Partie B – MongoDB : mongoimport (6 min)

```bash
time docker exec bd510-mongo mongoimport --username bd510 --password "${MONGO_PASSWORD}" \
  --authenticationDatabase admin --db bd510 --collection commandes_import --drop \
  --type csv --headerline --file /data/import/commandes.csv
```
```bash
msh --eval 'db.commandes_import.countDocuments()'
```
```bash
msh --eval 'db.commandes_import.findOne()'
```
```bash
msh --eval 'db.commandes_import.createIndex({ client_id: 1 }); db.commandes_import.countDocuments({ client_id: 42 })'
```

Résultat attendu : `10000 document(s) imported successfully`, les champs numériques importés comme **nombres** (détection automatique), la date comme **chaîne** (à convertir si on veut filtrer par période). `_id` est généré par MongoDB : `commande_id` reste un champ ordinaire.

---

## Partie C – Cassandra : cqlsh COPY (7 min)

```bash
cql
```

```cql
CREATE TABLE IF NOT EXISTS bd510.commandes_import (
  commande_id int PRIMARY KEY, client_id int, date date, produit text, categorie text,
  quantite int, prix_unitaire double, montant double, statut text);
```
```cql
COPY bd510.commandes_import (commande_id, client_id, date, produit, categorie, quantite, prix_unitaire, montant, statut)
  FROM '/data/import/commandes.csv' WITH HEADER = true;
```
```cql
SELECT COUNT(*) FROM bd510.commandes_import;
```
```cql
SELECT * FROM bd510.commandes_import WHERE commande_id = 66;
```

Résultat attendu : `10000 rows imported from 1 files in ... seconds (0 skipped)`, puis `10000` (avec un avertissement : un `COUNT(*)` sans clé de partition lit tout le cluster). La liste des colonnes du `COPY` doit suivre **l'ordre du fichier CSV**.

`COPY` convient jusqu'à quelques millions de lignes ; au-delà : **DSBulk**, ou génération des SSTables avec Spark (Cassandra Analytics). 

Quittez avec `exit` :

```cql
exit
```

---

## Partie D – Elasticsearch : API _bulk (7 min)

Conversion du CSV au format NDJSON de l'API `_bulk` (une ligne d'action, une ligne de document), avec `commande_id` comme identifiant :

```bash
cd ~/BD510
python3 scripts/csv2json.py es-bulk data/commandes.csv --index commandes_import --id commande_id > /tmp/commandes.ndjson
```
```bash
head -2 /tmp/commandes.ndjson
```
```bash
time esbulk '/_bulk?refresh=true&filter_path=errors,took' /tmp/commandes.ndjson
```
```bash
es GET '/commandes_import/_count'
```
```bash
es GET '/commandes_import/_mapping?filter_path=*.mappings.properties.date,*.mappings.properties.produit'
```
```bash
es POST '/commandes_import/_search?size=0&filter_path=aggregations' -d '{
  "aggs": {"ca_par_categorie": {"terms": {"field": "categorie.keyword"}, "aggs": {"ca": {"sum": {"field": "montant"}}}}}}'
```

Résultat attendu : `{"errors":false,"took":...}`, `"count":10000`, `date` détectée comme `date`, `produit` en `text` avec un sous-champ `keyword` (mapping dynamique), puis le chiffre d'affaires par catégorie. Vérifiez toujours `errors` : une réponse HTTP 200 peut contenir des documents rejetés.

---

## Partie E – Comparer (4 min)

| Moteur | Outil | Temps mesuré | Comptage |
|---|---|---|---|
| MongoDB | `mongoimport` | | |
| Cassandra | `cqlsh COPY` | | |
| Elasticsearch | `_bulk` | | |

**Pour aller plus loin – Neo4j** (`cyp`), 

On  démarre Neo4j sans arrêter les autres moteurs (+1 Go) :

```bash
lab ajoute neo4j
```

```cypher
cyp
```

```cypher
LOAD CSV WITH HEADERS FROM 'file:///commandes.csv' AS l
MATCH (c:Client {id: toInteger(l.client_id)})
MERGE (p:Produit {nom: l.produit})
MERGE (o:Commande {id: toInteger(l.commande_id)})
  SET o.date = date(l.date), o.montant = toFloat(l.montant), o.statut = l.statut
MERGE (c)-[:A_PASSE]->(o)
MERGE (o)-[:CONTIENT]->(p);
```

On sort : 

```cypher
:exit
```

## Solution

| Moteur | Choix | Justification |
|---|---|---|
| MongoDB | `_id` généré ou `_id = commande_id` (option `--columnsHaveTypes` ou conversion préalable) ; index sur `client_id` | la requête type passe par `client_id` ; la commande complète est un document |
| Cassandra | `PRIMARY KEY (commande_id)` pour la lecture par identifiant ; pour « commandes d'un client », une seconde table `((client_id), date, commande_id)` comme en HL7a | une table par requête |
| Elasticsearch | `_id = commande_id` | un rechargement remplace les documents au lieu de les dupliquer : import **idempotent** |

Ordres de grandeur sur un poste de formation : quelques secondes pour chacun des trois imports de 10 000 lignes. Les différences tiennent surtout au format (CSV analysé par l'outil, NDJSON déjà typé) et aux index créés pendant le chargement. Sur de gros volumes : lots de taille fixe, index secondaires créés **après** le chargement, rafraîchissement désactivé pendant l'import Elasticsearch.
