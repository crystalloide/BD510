# BD510 – Les fondamentaux du NoSQL

Hand-labs de la formation **BD510** (2 jours, 14 h) : manipuler les principales familles NoSQL et les comparer au relationnel, chaque hand-lab durant **30 minutes au plus**.

| | |
|---|---|
| Versions | **PostgreSQL 19**, **Redis 8.12**, **MongoDB 9.0**, **Cassandra 5.0**, **Neo4j 2026.10** (Community), **Elasticsearch 9.5.7**, **HBase 2.6.7** (autonome, démo D4) – Docker Engine 29.x + Compose v2 |
| Poste stagiaire | VM **Ubuntu 24.04** sous Hyper-V **ou** **Ubuntu 24.04 sous WSL2** – 4 vCPU, **8 Go de RAM** recommandés (6 Go minimum), 40 Go de disque |
| Architecture | un conteneur par moteur, **démarrés hand-lab par hand-lab** (`lab HL4`) : 4 Go de mémoire au plus en même temps ; Cassandra en anneau de 3 nœuds pour HL4, replica set MongoDB optionnel ; authentification activée, ports publiés sur 127.0.0.1 uniquement |
| Support | `BD510_Les_fondamentaux_du_NoSQL_v1.1.pptx` (les numéros de diapositives des labs renvoient à cette version) |

## Hand-labs

| Lab | Chapitre | Durée | Contenu |
|---|---|---|---|
| [HL00](labs/HL00-preparation-environnement.md) | Prérequis (TP00) | 45 min, avant la formation | Ubuntu 24.04, réglages système, Docker Engine, projet `~/BD510`, images |
| [HL1](labs/HL1-Transactions-MVCC-PostgreSQL.md) | 1 – Introduction | 20 min | Transactions ACID, MVCC (`xmin`/`xmax`), conflit en `REPEATABLE READ` |
| [HL2](labs/HL2-Redis-cle-valeur.md) | 2 – Caractéristiques | 20 min | Clé-valeur, TTL, hash, ensemble trié, recherche par contenu et index applicatif |
| [HL3](labs/HL3-MongoDB-documents.md) | 2 – Caractéristiques | 25 min | Documents imbriqués, `explain` (`COLLSCAN` → `IXSCAN`), pilote Python, `$lookup` |
| [HL4](labs/HL4-Cassandra-replication-quorum.md) | 2 – Caractéristiques | 30 min | Anneau de 3 nœuds, gossip, hachage cohérent, `ONE`/`QUORUM`/`ALL`, panne d'un nœud |
| [HL7a](labs/HL7a-Comparer-Redis-MongoDB-Cassandra.md) | 3 – Principaux acteurs | 30 min | Trois requêtes dans Redis, MongoDB et Cassandra |
| [HL7b](labs/HL7b-Comparer-Neo4j-Elasticsearch.md) | 3 – Principaux acteurs | 25 + 5 min | Les mêmes requêtes dans Neo4j et Elasticsearch, « ils ont aussi acheté », recherche floue |
| [HL8](labs/HL8-Cassandra-cle-composite.md) | 4 – Mise en œuvre | 25 min | Clé composite, `ALLOW FILTERING`, une table par requête |
| [HL9](labs/HL9-Import-en-masse.md) | 4 – Mise en œuvre | 30 min | `mongoimport`, `cqlsh COPY`, API `_bulk` sur 10 000 commandes |
| [HL5](labs/HL5-MongoDB-replica-set.md) | optionnel | 20 min | Replica set, `w: "majority"`, élection |
| [HL10](labs/HL10-Arbre-de-decision.md) | optionnel | 20 min | Arbre de décision : quatre cas d'usage (papier) |
| [Démos D1 à D5](labs/Demos-formateur.md) | formateur | 10 à 15 min | Map/reduce, séries temporelles, bascule de replica set, HBase shell, cinq moteurs |

## Démarrage rapide

```bash
cd ~/
```
```bash
rm -Rf ~/BD510
```
```bash
git clone https://github.com/crystalloide/BD510.git ~/BD510
```
```bash
cd ~/BD510
find . \( -name '*.sh' -o -name '*.py' \) -exec chmod +x {} +   # droits d'exécution
```
```bash
./scripts/init-env.sh               # génère docker/.env (versions, mots de passe, mémoire)
```
```bash
./scripts/check-prereqs.sh          # prérequis (HL00)
```

Si besoin : 
```bash
sudo apt install python3.12-venv
```

```bash
python3 -m venv ~/BD510/.venv && ~/BD510/.venv/bin/pip install pymongo
```

```bash
source scripts/bd510-env.sh         # fonctions lab / pg / rcli / msh / cql / nt / cyp / es
```
```bash
lab telecharge                      # images des moteurs + construction de l'image HBase (~6,5 Go, une fois)
```
```bash
lab HL1                             # démarre PostgreSQL seul, pour le premier hand-lab
```

Au début de chaque hand-lab, `lab <lab>` démarre ses moteurs et arrête les autres (voir ci-dessous).

Mots de passe : `bd510_passwords`. Interface Neo4j : <http://localhost:7474> (utilisateur `neo4j`).

## Un hand-lab, ses moteurs

Seuls les moteurs du hand-lab en cours tournent. `lab <lab>` (script `scripts/lab.sh`) arrête les moteurs inutiles, puis démarre ceux du lab et attend qu'ils soient *healthy*. Les données des moteurs arrêtés restent dans leurs volumes : elles reviennent au prochain démarrage.

| Commande | Moteurs démarrés | Limite mémoire |
|---|---|---|
| `lab HL1` | `postgres` | 0,25 Go |
| `lab HL2` | `redis` | 0,38 Go |
| `lab HL3` | `mongo` | 0,75 Go |
| `lab HL4` | `cass1`, `cass2`, `cass3` (anneau de 3 nœuds, 3 à 5 min) | 3,75 Go |
| `lab HL5` | `mongo-rs1` à `mongo-rs3` (replica set) | 1,5 Go |
| `lab HL7a` | `redis`, `mongo`, `cass1` | 2,38 Go |
| `lab HL7b` | `neo4j`, `elasticsearch` | 3 Go |
| `lab HL8` | `cass1` | 1,25 Go |
| `lab HL9` | `mongo`, `cass1`, `elasticsearch` (+ `lab ajoute neo4j` pour le bonus) | 4 Go (5 Go) |
| `lab D1`, `lab D2` | `mongo` | 0,75 Go |
| `lab D3` | `mongo-rs1` à `mongo-rs3` | 1,5 Go |
| `lab D4` | `hbase` (HBase autonome : HMaster, RegionServer et ZooKeeper dans une JVM) | 1 Go |
| `lab D5` | `redis`, `mongo`, `cass1`, `neo4j`, `elasticsearch` (poste formateur) | 5,38 Go |

Ces limites sont des plafonds (`mem_limit`) : la consommation réelle est plus basse. Sur un poste de moins de 7 Gio, Elasticsearch reçoit 1,5 Go au lieu de 2 Go (`init-env.sh`).

Autres commandes : `lab liste` (ce tableau), `lab etat` (conteneurs démarrés et mémoire utilisée), `lab ajoute <service>` (démarre sans rien arrêter), `lab stop` (arrête tout, données conservées), `lab verifie` (teste chaque moteur l'un après l'autre).

Cassandra : HL4 utilise un anneau de 3 nœuds, les labs suivants `cass1` seul. En fin de HL4, `lab cassandra-solo` retire proprement `cass2` et `cass3` de l'anneau (`nodetool decommission`) ; si vous l'oubliez, le premier lab suivant qui utilise `cass1` le fait automatiquement.

Chaque service appartient à un profil Compose (un par moteur) : `docker compose up -d` seul ne démarre donc rien (`no service selected`).

## Arborescence

```text
BD510/
├── labs/                      hand-labs Markdown (HL00 à HL10) et démonstrations formateur
├── scripts/
│   ├── check-prereqs.sh       vérification du poste
│   ├── init-env.sh            génère docker/.env (secrets, versions, mémoire)
│   ├── bd510-env.sh           fonctions pg, rcli, msh, cql, nt, cyp, es, esbulk
│   ├── lab.sh                 démarre les moteurs d'un hand-lab et arrête les autres (lab HL4)
│   ├── load-hl7.sh            chargement du jeu HL7 dans les 5 moteurs
│   ├── csv2json.py            CSV -> NDJSON (MongoDB, _bulk) et RESP (Redis)
│   ├── hl3_requete.py         requête MongoDB depuis Python (pymongo)
│   └── reset-lab.sh           remise à zéro (conteneurs et volumes)
├── docker/
│   ├── docker-compose.yml     postgres, redis, mongo, cass1-3, neo4j, elasticsearch, mongo-rs1-3
│   ├── .env                   généré, NON versionné (secrets)
│   ├── postgres/init/         table comptes (HL1)
│   ├── hbase/                 image HBase autonome (Dockerfile, hbase-site.xml) pour la démo D4
│   └── mongo-rs/init-rs.js    initialisation du replica set
└── data/
    ├── generators/gen_dataset.py   générateur déterministe (graine 510)
    ├── clients.csv, commandes.csv, commandes_hl7.csv, mesures.csv, alertes.csv
    └── expected-results.txt        résultats attendus (corrigé)
```

## Remise à zéro

```bash
~/BD510/scripts/reset-lab.sh          # conteneurs et volumes
~/BD510/scripts/reset-lab.sh --all    # + fichier .env (nouveaux mots de passe)
```
