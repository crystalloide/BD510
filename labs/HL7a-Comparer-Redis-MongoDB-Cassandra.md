## BD510 – HL7a : comparer les moteurs (1/2) – Redis, MongoDB, Cassandra

> **Chapitre 3 – Principaux acteurs** (diapositives 70 à 73 du support v1.1)
> Prérequis : profils du jour 2 actifs (voir partie A) – Durée : **30 min**
> Jeu de données : `data/clients.csv` (50 clients) et `data/commandes_hl7.csv` (300 commandes).

## Objectifs

Exécuter **trois requêtes** dans chaque moteur et remplir la grille :

| Requête | Redis | MongoDB | Cassandra |
|---|---|---|---|
| R1 – un client par son identifiant (42) | | | |
| R2 – les clients d'une ville (Lyon) | | | |
| R3 – les commandes d'un client (42) | | | |

Pour chaque case : **possible ?** **simple ?** **index ou table supplémentaire nécessaire ?**

---

## Partie A – Démarrer le jour 2 et charger les données (5 min)

Rechargez d'abord les fonctions d'aide (elles retirent du shell une éventuelle variable `COMPOSE_PROFILES` qui masquerait le fichier `docker/.env`) :

```bash
source ~/BD510/scripts/bd510-env.sh
```

Poste à **12 Go ou plus** (anneau de 3 nœuds conservé) :

```bash
~/BD510/scripts/set-profiles.sh cassandra3,j2
```

Poste à **8 Go** (nœuds 2 et 3 retirés en fin de HL4) :

```bash
~/BD510/scripts/set-profiles.sh j2
docker stop bd510-postgres
```

Puis, dans les deux cas :

```bash
cd ~/BD510/docker && docker compose up -d
~/BD510/scripts/load-hl7.sh redis mongo cassandra
```

Vérifiez que `bd510-neo4j` et `bd510-elasticsearch` apparaissent dans `docker ps` (sinon : `unset COMPOSE_PROFILES` puis de nouveau `docker compose up -d`).

Résultat attendu du chargement : `errors: 0` pour Redis, `50 clients, 300 commandes` pour MongoDB, `50 rows imported` et `300 rows imported` pour Cassandra.

Modèles chargés :

- **Redis** : un hash `client:<id>`, un hash `commande:<id>`, une liste `client:<id>:commandes` ;
- **MongoDB** : collections `clients` et `commandes` (référence `client_id`) ;
- **Cassandra** : tables `bd510.clients` (clé `client_id`) et `bd510.commandes_par_client` (partition `client_id`, tri par date).

---

## Partie B – Redis (8 min)

```bash
rcli HGETALL client:42
rcli LRANGE client:42:commandes 0 -1
rcli HGETALL commande:66
```

Pour R2, pas de requête par contenu : parcourez les clés (notez le filtre sur le nom de clé, la liste `client:42:commandes` partage le préfixe).

```bash
for k in $(rcli --scan --pattern 'client:*' | grep -E '^client:[0-9]+$'); do
  [ "$(rcli HGET "$k" ville)" = "Lyon" ] && echo "$k"
done | sort -t: -k2 -n
```

---

## Partie C – MongoDB (7 min)

```bash
msh
```

```js
db.clients.findOne({ _id: 42 })
db.clients.find({ ville: "Lyon" }, { nom: 1 }).sort({ _id: 1 })
db.commandes.find({ client_id: 42 }, { date: 1, produit: 1, montant: 1 }).sort({ date: 1 })
db.commandes.find({ client_id: 42 }).explain("executionStats").executionStats.totalDocsExamined
db.commandes.createIndex({ client_id: 1 })
db.commandes.find({ client_id: 42 }).explain("executionStats").executionStats.totalDocsExamined
```

Résultat attendu : 300 documents examinés sans index, 5 avec l'index.

---

## Partie D – Cassandra (8 min)

```bash
cql
```

```cql
USE bd510;
SELECT * FROM clients WHERE client_id = 42;
SELECT * FROM commandes_par_client WHERE client_id = 42;
SELECT client_id, nom FROM clients WHERE ville = 'Lyon';
```

La troisième requête est **refusée** :

```text
InvalidRequest: ... Cannot execute this query as it might involve data filtering and thus may have unpredictable performance. If you want to execute this query despite the performance unpredictability, use ALLOW FILTERING
```

Trois solutions, à comparer :

```cql
SELECT client_id, nom FROM clients WHERE ville = 'Lyon' ALLOW FILTERING;
CREATE INDEX IF NOT EXISTS clients_ville ON clients (ville) USING 'sai';
SELECT client_id, nom FROM clients WHERE ville = 'Lyon';
```

La troisième solution, la plus « Cassandra », est une table dédiée `clients_par_ville` avec `PRIMARY KEY ((ville), client_id)`, alimentée par l'application en même temps que `clients`.

---

## Partie E – Restitution (2 min)

Complétez la grille, puis comparez-la avec la solution.

## Solution

| Requête | Redis | MongoDB | Cassandra |
|---|---|---|---|
| R1 – client 42 | **Oui, simple** : `HGETALL client:42` (accès par la clé) | **Oui, simple** : `findOne({_id: 42})` (index `_id` natif) | **Oui, simple** : clé de partition `client_id` |
| R2 – clients de Lyon | **Non** sans index applicatif : parcours de toutes les clés, ou ensemble `ville:Lyon` maintenu par l'application (ou moteur de requêtes de Redis 8) | **Oui, simple** : filtre sur tout champ ; index conseillé au-delà de quelques milliers de documents | **Refusée** par défaut : `ALLOW FILTERING` (parcours complet), index SAI, ou table `clients_par_ville` |
| R3 – commandes du client 42 | **Oui**, car **prévu dans le modèle** : liste `client:42:commandes` puis un `HGETALL` par commande | **Oui** : index sur `client_id` (300 → 5 documents examinés) | **Oui, simple** : table `commandes_par_client` conçue pour cette requête |

Résultats : 11 clients à Lyon (identifiants 11, 13, 16, 17, 21, 27, 33, 36, 38, 42, 43) ; 5 commandes pour le client 42 (identifiants 66, 69, 70, 118, 277). Voir `data/expected-results.txt`.

**Conclusion** : la requête par ville est impossible ou coûteuse dans Redis et dans Cassandra **sans modèle adapté**. Un moteur clé-valeur ou orienté colonnes se modélise à partir des requêtes ; MongoDB tolère mieux les requêtes non prévues.
