## BD510 – Démonstrations formateur (D1 à D5)

> Cinq démonstrations de 10 à 15 min, intégrées aux créneaux de cours de l'horogramme.
> Environnement : le même que celui des stagiaires (`source ~/BD510/scripts/bd510-env.sh`), plus la pile du dépôt **crystalloide/HDD** pour HBase (D4).
> MongoDB a l'authentification activée : ouvrez toujours `mongosh` avec la fonction **`msh`** (utilisateur `bd510`, base `bd510`), jamais avec un simple `docker exec -it bd510-mongo mongosh`, qui se connecte sans compte et reçoit `Unauthorized`.

| Démo | Moment | Diapositives v1.1 | Durée |
|---|---|---|---|
| D1 – Comptage de mots en map/reduce | Jour 1, après-midi | 46 | 10 min |
| D2 – Séries temporelles | Jour 1, matin | 33 | 10 min |
| D3 – Bascule d'un replica set MongoDB | Jour 2, matin | 58 | 10 min |
| D4 – HBase shell | Jour 2, matin | 62, 63 | 10 min |
| D5 – Une même donnée, cinq écritures | Jour 2, matin | 70 à 72 | 15 min |

---

## D1 – Comptage de mots en map/reduce (MongoDB et Python)

```bash
msh
```

```js
db.phrases.drop()
db.phrases.insertMany([{ t: "chat chien" }, { t: "chien oiseau" }, { t: "chat chat" }])
db.phrases.aggregate([
  { $project: { mots: { $split: ["$t", " "] } } },   // map : chaque phrase -> liste de mots
  { $unwind: "$mots" },                               // un couple (mot, 1) par occurrence
  { $group: { _id: "$mots", n: { $sum: 1 } } },       // regroupement par cle + reduce (somme)
  { $sort: { n: -1, _id: 1 } }
])
```

Résultat attendu : `chat 3`, `chien 2`, `oiseau 1`, exactement le schéma de la diapositive 46. Le même calcul en Python, étape par étape :

```bash
python3 - <<'EOF'
from functools import reduce
phrases = ["chat chien", "chien oiseau", "chat chat"]
couples = [(mot, 1) for p in phrases for mot in p.split()]           # map
groupes = {}
for mot, un in couples:                                               # regroupement (shuffle)
    groupes.setdefault(mot, []).append(un)
print({mot: reduce(lambda a, b: a + b, uns) for mot, uns in groupes.items()})   # reduce
EOF
```

Message : `mapReduce` est déprécié dans MongoDB depuis la 5.0 au profit du pipeline d'agrégation ; Spark généralise le même principe en mémoire.

---

## D2 – Séries temporelles (collection time series MongoDB)

```bash
msh
```

```js
db.temperatures.drop()
db.createCollection("temperatures", {
  timeseries: { timeField: "ts", metaField: "capteur", granularity: "minutes" },
  expireAfterSeconds: 60 * 60 * 24 * 395                 // retention : 13 mois
})
const debut = ISODate("2026-12-07T00:00:00Z"); const docs = [];
for (let i = 0; i < 2880; i++) {                          // 2 jours, une mesure par minute
  docs.push({ ts: new Date(debut.getTime() + i * 60000),
              capteur: { id: "c17", site: "lyon" },
              valeur: Math.round((20 + 3 * Math.sin(i / 230)) * 100) / 100 });
}
db.temperatures.insertMany(docs).insertedIds.length
db.temperatures.aggregate([                               // sous-echantillonnage : moyenne horaire
  { $match: { "capteur.site": "lyon" } },
  { $group: { _id: { $dateTrunc: { date: "$ts", unit: "hour" } }, moyenne: { $avg: "$valeur" } } },
  { $sort: { _id: 1 } }, { $limit: 4 }
])
db.temperatures.aggregate([                               // moyenne mobile sur 10 mesures
  { $setWindowFields: { partitionBy: "$capteur.id", sortBy: { ts: 1 },
      output: { mm10: { $avg: "$valeur", window: { documents: [-9, 0] } } } } },
  { $limit: 3 }, { $project: { _id: 0, ts: 1, valeur: 1, mm10: 1 } }
])
db.temperatures.aggregate([{ $collStats: { storageStats: {} } }, { $project: { "storageStats.storageSize": 1, "storageStats.timeseries": 1 } }])
```

Message : les 2 880 mesures sont regroupées en *buckets* compressés par capteur et par période (voir `storageStats`) ; la rétention et l'agrégation par période sont natives. Les moteurs spécialisés (InfluxDB 3, TimescaleDB) poussent plus loin compression et requêtes temporelles.

---

## D3 – Bascule d'un replica set MongoDB

Le replica set (`mongo-rs1` à `mongo-rs3`) appartient au profil Compose `rs`, qui n'est **pas** démarré par défaut. Il ajoute environ 1,5 Go de mémoire.

**Étape 1 – Démarrer le replica set** (avant la séance, 2 min) :

```bash
source ~/BD510/scripts/bd510-env.sh      # retire du shell une ancienne variable COMPOSE_PROFILES
~/BD510/scripts/set-profiles.sh +rs      # ajoute le profil rs aux profils actifs
cd ~/BD510/docker && docker compose up -d
docker ps --format '{{.Names}}\t{{.Status}}' | grep mongo-rs
docker logs bd510-mongo-rs-init
```

Résultat attendu : `bd510-mongo-rs1`, `bd510-mongo-rs2` et `bd510-mongo-rs3` sont `Up`, et le journal de `bd510-mongo-rs-init` affiche `replica set rs0 initialise` (ce conteneur s'arrête ensuite : c'est normal). Si `set-profiles.sh` affiche un avertissement `ATTENTION : COMPOSE_PROFILES ... masque docker/.env`, lancez `unset COMPOSE_PROFILES` puis de nouveau `docker compose up -d`.

**Étape 2 – Repérer le primaire** (en séance) :

```bash
PRIMAIRE=$(docker exec bd510-mongo-rs1 mongosh --quiet --eval 'db.hello().primary' | grep -o 'mongo-rs[1-3]')
echo "Primaire : ${PRIMAIRE}"
docker exec bd510-mongo-rs1 mongosh --quiet --eval 'rs.status().members.map(m => m.name + " " + m.stateStr)'
```

Résultat attendu : un membre `PRIMARY`, deux `SECONDARY`. Si `Primaire :` est vide, l'élection initiale n'est pas terminée : attendez 10 secondes et relancez.

**Étape 3 – Écrire avec un accusé de majorité** :

```bash
docker exec "bd510-${PRIMAIRE}" mongosh --quiet --eval \
  'db.getSiblingDB("d3").ventes.insertOne({ produit: "Clavier" }, { writeConcern: { w: "majority" } })'
```

**Étape 4 – Arrêter le primaire et observer l'élection** :

```bash
docker stop "bd510-${PRIMAIRE}"
TEMOIN=$(for m in mongo-rs1 mongo-rs2 mongo-rs3; do [ "$m" != "${PRIMAIRE}" ] && echo "$m" && break; done)
sleep 15
docker exec "bd510-${TEMOIN}" mongosh --quiet --eval 'rs.status().members.map(m => m.name + " " + m.stateStr)'
```

Résultat attendu : l'ancien primaire est `(not reachable/healthy)` et l'un des deux autres membres est devenu `PRIMARY`.

**Étape 5 – Retour de l'ancien primaire** :

```bash
docker start "bd510-${PRIMAIRE}"
sleep 15
docker exec "bd510-${TEMOIN}" mongosh --quiet --eval 'rs.status().members.map(m => m.name + " " + m.stateStr)'
```

Résultat attendu : l'ancien primaire revient comme `SECONDARY` ; il ne reprend pas sa place automatiquement.

**Étape 6 – Libérer la mémoire** (après la démonstration) :

```bash
~/BD510/scripts/set-profiles.sh -rs
cd ~/BD510/docker && docker compose stop mongo-rs1 mongo-rs2 mongo-rs3
```

Message : élection en une dizaine de secondes (`electionTimeoutMillis` = 10 s), majorité de 2 votants sur 3 ; une écriture confirmée en `w: "majority"` survit à la bascule. Détails et questions : HL5.

---

## D4 – HBase shell (pile du dépôt crystalloide/HDD)

```text
create 'clients', 'info', {NAME => 'stats', VERSIONS => 3}
put 'clients', 'client#0042', 'info:nom', 'Durand'
put 'clients', 'client#0042', 'info:ville', 'Lyon'
put 'clients', 'client#0042', 'stats:visites', '16'
put 'clients', 'client#0042', 'stats:visites', '17'
put 'clients', 'client#0057', 'info:nom', 'Martin'
put 'clients', 'client#0103', 'info:nom', 'Petit'
put 'clients', 'client#0103', 'info:ville', 'Lille'
get 'clients', 'client#0042'
get 'clients', 'client#0042', {COLUMN => 'stats:visites', VERSIONS => 3}
scan 'clients', {STARTROW => 'client#0050', STOPROW => 'client#0200'}
describe 'clients'
```

Message : familles déclarées à la création, colonnes libres, plusieurs versions horodatées par cellule, `scan` sur une plage de clés triées : la table de la diapositive 63.

---

## D5 – Une même donnée, cinq écritures et cinq lectures

Profil du jour 2 démarré (`cassandra3,j2` ou `j2`).

```bash
rcli HSET client:42 nom Durand ville Lyon
rcli HGETALL client:42
msh --eval 'db.demo.insertOne({ _id: 42, nom: "Durand", ville: "Lyon" }); db.demo.find({ ville: "Lyon" })'
cql -e "CREATE KEYSPACE IF NOT EXISTS demo WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 1};
        CREATE TABLE IF NOT EXISTS demo.clients (id int PRIMARY KEY, nom text, ville text);
        INSERT INTO demo.clients (id, nom, ville) VALUES (42, 'Durand', 'Lyon');
        SELECT * FROM demo.clients WHERE id = 42;"
cyp "CREATE (:Demo {id: 42, nom: 'Durand', ville: 'Lyon'})"
cyp "MATCH (c:Demo {ville: 'Lyon'}) RETURN c"
es PUT '/demo/_doc/42?refresh=true' -d '{"nom": "Durand", "ville": "Lyon"}'
es GET '/demo/_search?q=ville:lyon&filter_path=hits.hits._source'
```

Message : même intention, cinq syntaxes ; Redis ne retrouve que par la clé, MongoDB par tout champ, Cassandra par la clé de partition, Neo4j par motif, Elasticsearch par le texte.

Nettoyage : `rcli DEL client:42`, `msh --eval 'db.demo.drop()'`, `cql -e 'DROP KEYSPACE demo;'`, `cyp 'MATCH (c:Demo) DELETE c'`, `es DELETE /demo`.
