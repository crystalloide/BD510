# BD510 – Les fondamentaux du NoSQL

Hand-labs de la formation **BD510** (2 jours, 14 h) : manipuler les principales familles NoSQL et les comparer au relationnel, chaque hand-lab durant **30 minutes au plus**.

| | |
|---|---|
| Versions | **PostgreSQL 19**, **Redis 8.12**, **MongoDB 9.0**, **Cassandra 5.0**, **Neo4j 2026.10** (Community), **Elasticsearch 9.5.7** – Docker Engine 29.x + Compose v2 |
| Poste stagiaire | VM **Ubuntu 24.04** sous Hyper-V **ou** **Ubuntu 24.04 sous WSL2** – 4 vCPU, **12 Go de RAM** recommandés (8 Go minimum), 40 Go de disque |
| Architecture | un conteneur par moteur, Cassandra en anneau de 3 nœuds, replica set MongoDB optionnel ; authentification activée, ports publiés sur 127.0.0.1 uniquement |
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
cd ~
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
```bash
source scripts/bd510-env.sh         # fonctions pg / rcli / msh / cql / nt / cyp / es
```
```bash
cd docker && docker compose up -d   # jour 1 : postgres, redis, mongo, cass1, cass2, cass3
```

Jour 2 : `~/BD510/scripts/set-profiles.sh cassandra3,j2` (12 Go et plus) ou `j2` (8 Go), puis `docker compose up -d` (ajoute Neo4j et Elasticsearch).

Mots de passe : `bd510_passwords`. Interface Neo4j : <http://localhost:7474> (utilisateur `neo4j`).

## Profils Docker Compose

| Profil | Services ajoutés | Utilisation |
|---|---|---|
| *(aucun)* | `postgres`, `redis`, `mongo`, `cass1` | HL1, HL2, HL3 |
| `cassandra3` | `cass2`, `cass3` | HL4 ; jour 2 sur les postes à 12 Go et plus |
| `j2` | `neo4j`, `elasticsearch` | HL7a, HL7b, HL8, HL9 |
| `rs` | `mongo-rs1` à `mongo-rs3`, `mongo-rs-init` | HL5, démo D3 |

Les profils actifs sont dans la variable `COMPOSE_PROFILES` de `docker/.env`, modifiée par `scripts/set-profiles.sh`.

## Arborescence

```text
BD510/
├── labs/                      hand-labs Markdown (HL00 à HL10) et démonstrations formateur
├── scripts/
│   ├── check-prereqs.sh       vérification du poste
│   ├── init-env.sh            génère docker/.env (secrets, versions, mémoire)
│   ├── bd510-env.sh           fonctions pg, rcli, msh, cql, nt, cyp, es, esbulk
│   ├── set-profiles.sh        profils Compose actifs (jour 1, jour 2, replica set)
│   ├── load-hl7.sh            chargement du jeu HL7 dans les 5 moteurs
│   ├── csv2json.py            CSV -> NDJSON (MongoDB, _bulk) et RESP (Redis)
│   ├── hl3_requete.py         requête MongoDB depuis Python (pymongo)
│   └── reset-lab.sh           remise à zéro (conteneurs et volumes)
├── docker/
│   ├── docker-compose.yml     postgres, redis, mongo, cass1-3, neo4j, elasticsearch, mongo-rs1-3
│   ├── .env                   généré, NON versionné (secrets)
│   ├── postgres/init/         table comptes (HL1)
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
