## BD510 – HL7a : comparer les moteurs (1/2) – Redis, MongoDB, Cassandra

> **Chapitre 3 – Principaux acteurs** (diapositives 70 à 73 du support v1.1)
> 
> Démarrage : `lab HL7a` (Redis, MongoDB, Cassandra sur `cass1`) – Durée : **30 min**
> 
> Jeu de données : `data/clients.csv` (50 clients) et `data/commandes_hl7.csv` (300 commandes).

## Objectifs

Exécuter **trois requêtes** dans chaque moteur et remplir la grille :

| Requête | Redis | MongoDB | Cassandra |
|---|---|---|---|
| R1 – un client par son identifiant (42) | | | |
| R2 – les clients d'une ville (Lyon) | | | |
| R3 – les commandes d'un client (42) | | | |

Pour chaque case : **possible ?** **simple ?** **index ou table supplémentaire nécessaire ?**

Les trois requêtes ne posent pas le même problème. R1 cherche **par la clé**. R2 cherche **par le contenu** (un champ qui n'est pas la clé). R3 suit le **lien** entre un client et ses commandes.

---

## Partie A – Démarrer les trois moteurs et charger les données (5 min)

```bash
lab HL7a
~/BD510/scripts/load-hl7.sh redis mongo cassandra
```

**Ligne par ligne**

- `lab HL7a` : démarre `bd510-redis`, `bd510-mongo` et `bd510-cass1` (Cassandra sur un seul nœud) et arrête les autres moteurs. Si l'anneau de HL4 compte encore 3 nœuds, il retire d'abord `cass2` et `cass3` (environ 2 minutes, voir HL4, partie F).
- `~/BD510/scripts/load-hl7.sh redis mongo cassandra` : charge les deux fichiers CSV dans les trois moteurs nommés en arguments. Chaque moteur reçoit les **mêmes données** dans un **modèle différent**, adapté à sa façon de stocker (voir ci-dessous).

Résultat attendu du chargement : `errors: 0` pour Redis, `50 clients, 300 commandes` pour MongoDB, `50 rows imported` et `300 rows imported` pour Cassandra.

- `errors: 0` : Redis n'a refusé aucune des commandes d'écriture envoyées par le script.
- `50 clients, 300 commandes` : nombre de documents insérés dans chacune des deux collections MongoDB.
- `50 rows imported` et `300 rows imported` : nombre de lignes CSV importées dans chacune des deux tables Cassandra.

Modèles chargés :

- **Redis** : un hash `client:<id>`, un hash `commande:<id>`, une liste `client:<id>:commandes` ;
- **MongoDB** : collections `clients` et `commandes` (référence `client_id`) ;
- **Cassandra** : tables `bd510.clients` (clé `client_id`) et `bd510.commandes_par_client` (partition `client_id`, tri par date).

Dans Redis, la liste `client:<id>:commandes` contient les identifiants des commandes du client : c'est un index **construit à l'avance pour R3**. Dans MongoDB, chaque commande contient le `client_id` de son client, comme une clé étrangère en SQL, mais sans contrôle d'intégrité. Dans Cassandra, la table `commandes_par_client` range dans une même partition toutes les commandes d'un client : elle a été conçue **pour répondre à R3**.

---

## Partie B – Redis (8 min)

Les commandes de cette partie se lancent depuis le terminal bash : `rcli` suivi d'une commande Redis exécute cette seule commande, puis rend la main.

Pour R1 : un client par son identifiant (42)

```bash
rcli HGETALL client:42
```

**Ligne par ligne**

- `rcli HGETALL client:42` : lit tous les champs du hash `client:42`, en un seul accès direct par la clé. Retour : une liste qui alterne nom de champ et valeur (`1) "nom"`, `2) "…"`, etc.).

Pour R2,  les clients d'une ville (Lyon) => pas de requête par contenu : il faut parcourir toutes les clés (notez le filtre sur le nom de clé, la liste `client:42:commandes` partage le préfixe).

```bash
for k in $(rcli --scan --pattern 'client:*' | grep -E '^client:[0-9]+$'); do
  [ "$(rcli HGET "$k" ville)" = "Lyon" ] && echo "$k"
done | sort -t: -k2 -n
```

**Ligne par ligne**

- `rcli --scan --pattern 'client:*'` : énumère toutes les clés dont le nom commence par `client:`, une par ligne. redis-cli enchaîne lui-même les appels `SCAN` jusqu'à la fin du parcours. Cette liste contient les hash `client:<id>`, mais aussi les listes `client:<id>:commandes`.
- `| grep -E '^client:[0-9]+$'` : ne garde que les noms de la forme exacte `client:` suivi de chiffres (`^` = début, `[0-9]+` = un ou plusieurs chiffres, `$` = fin). Les listes `client:<id>:commandes` sont écartées : un `HGET` sur une liste échouerait avec l'erreur `WRONGTYPE`.
- `for k in $( … ); do` : la boucle reçoit tour à tour chaque clé retenue dans la variable `k`.
- `[ "$(rcli HGET "$k" ville)" = "Lyon" ] && echo "$k"` : pour chaque client, un appel à Redis lit le champ `ville` et le compare à `Lyon` ; si le test réussit, `&&` déclenche l'affichage de la clé. Hors terminal, redis-cli affiche la valeur sans guillemets, ce qui permet la comparaison.
- `done | sort -t: -k2 -n` : en fin de boucle, la liste des clés trouvées passe par `sort`. `SCAN` renvoie les clés dans un ordre quelconque, alors `sort` les trie : `-t:` découpe chaque ligne sur le caractère `:`, `-k2` trie sur le deuxième morceau (l'identifiant), `-n` compare des nombres (`13` avant `110`, alors qu'un tri alphabétique placerait `110` avant `13`).

Retour : 11 clés, de `client:11` à `client:43` (voir la solution). Pour obtenir ces 11 clients, il a fallu lister toutes les clés `client:*` et faire un aller-retour vers Redis pour chacun des 50 clients.

Pour R3 : les commandes d'un client (42) 

```bash
rcli LRANGE client:42:commandes 0 -1
```
```bash
rcli HGETALL commande:66
```

**Ligne par ligne**

- `rcli LRANGE client:42:commandes 0 -1` : lit les éléments de la liste, de la position `0` (le premier) à `-1` (le dernier), donc toute la liste. Retour : les identifiants des 5 commandes du client 42.
- `rcli HGETALL commande:66` : lit le détail d'une de ces commandes (date, produit, montant…). Il faut un `HGETALL` par commande : 1 lecture de la liste, puis 5 lectures de hash. Redis ne fait pas de jointure : c'est l'application qui suit les identifiants d'une clé à l'autre.

---

## Partie C – MongoDB (7 min)

```bash
msh
```

`msh` ouvre une session `mongosh` (le shell JavaScript de MongoDB), déjà authentifiée et positionnée sur la base du lab : `db` désigne cette base, et `db.clients` sa collection `clients`.

```js
db.clients.findOne({ _id: 42 })
```
```js
db.clients.find({ ville: "Lyon" }, { nom: 1 }).sort({ _id: 1 })
```
```js
db.commandes.find({ client_id: 42 }, { date: 1, produit: 1, montant: 1 }).sort({ date: 1 })
```

**Ligne par ligne**

- `db.clients.findOne({ _id: 42 })` (R1) : renvoie le premier document dont le champ `_id` vaut 42, ou `null` s'il n'existe pas. Chaque collection possède un index unique sur `_id`, créé automatiquement : l'accès est direct. `42` est un nombre : `"42"` (une chaîne) ne trouverait rien.
- `db.clients.find({ ville: "Lyon" }, { nom: 1 }).sort({ _id: 1 })` (R2) : le premier argument est le **filtre** (les clients dont `ville` vaut exactement `"Lyon"`, majuscule comprise). Le second est la **projection** : seul le champ `nom` est renvoyé, avec `_id`, inclus par défaut (pour l'exclure : `_id: 0`). `.sort({ _id: 1 })` trie par identifiant croissant (`-1` = décroissant). Retour : 11 documents de la forme `{ _id: 11, nom: '…' }`.
- `db.commandes.find({ client_id: 42 }, { date: 1, produit: 1, montant: 1 }).sort({ date: 1 })` (R3) : cherche les commandes dont le champ `client_id` vaut 42, ne renvoie que la date, le produit et le montant (plus `_id`), triées par date croissante. Retour : 5 documents. Comme R2, cette requête filtre sur un champ quelconque : MongoDB accepte la requête même sans index prévu.

```js
db.commandes.find({ client_id: 42 }).explain("executionStats").executionStats.totalDocsExamined
```
```js
db.commandes.createIndex({ client_id: 1 })
```
```js
db.commandes.find({ client_id: 42 }).explain("executionStats").executionStats.totalDocsExamined
```

**Ligne par ligne**

- `db.commandes.find({ client_id: 42 }).explain("executionStats")` : exécute la requête et renvoie, au lieu des documents, le compte rendu de son exécution. `.executionStats.totalDocsExamined` n'en garde que le nombre de documents lus pour trouver le résultat. Retour : `300`. Sans index sur `client_id`, MongoDB lit toute la collection (étape `COLLSCAN`, pour *collection scan*) pour ne garder que 5 documents.
- `db.commandes.createIndex({ client_id: 1 })` : crée un index sur le champ `client_id`, trié par ordre croissant (`1`). Retour : `client_id_1`, le nom donné automatiquement à l'index (nom du champ suivi de l'ordre).
- La même mesure, relancée : MongoDB utilise maintenant l'index (étape `IXSCAN`), puis lit uniquement les documents concernés. Retour : `5`.

Résultat attendu : 300 documents examinés sans index, 5 avec l'index.

```js
exit
```

`exit` ferme `mongosh` et revient au terminal bash.

---

## Partie D – Cassandra (8 min)

```bash
cql
```

`cql` ouvre une session `cqlsh` (le client en ligne de commande de Cassandra) sur le nœud `cass1`, déjà authentifiée. L'invite est `cqlsh>`. Chaque instruction CQL se termine par `;`.

```cql
USE bd510;
```
```cql
SELECT * FROM clients WHERE client_id = 42;
```
```cql
SELECT * FROM commandes_par_client WHERE client_id = 42;
```
```cql
SELECT client_id, nom FROM clients WHERE ville = 'Lyon';
```

**Ligne par ligne**

- `USE bd510;` : sélectionne le *keyspace* `bd510` (l'équivalent d'une base de données) ; les noms de tables suivants s'y rapportent. L'invite devient `cqlsh:bd510>`.
- `SELECT * FROM clients WHERE client_id = 42;` (R1) : `client_id` est la clé de partition. Cassandra calcule son jeton (un hachage de la clé), en déduit le nœud qui détient la partition et lit une seule ligne. Retour : un tableau d'une ligne, suivi de `(1 rows)`. Avec `SELECT *`, cqlsh affiche d'abord les colonnes de la clé primaire, puis les autres par ordre alphabétique.
- `SELECT * FROM commandes_par_client WHERE client_id = 42;` (R3) : lit une seule partition, celle du client 42. Les lignes y sont stockées déjà triées par la colonne de regroupement (la date) : aucun tri n'est calculé à la lecture. Retour : 5 lignes, suivies de `(5 rows)`.
- `SELECT client_id, nom FROM clients WHERE ville = 'Lyon';` (R2) : filtre sur `ville`, une colonne qui ne fait pas partie de la clé primaire et n'a pas d'index. Cassandra ne sait pas où se trouvent ces lignes : il faudrait lire toutes les partitions de tous les nœuds. Elle refuse donc la requête.

La troisième requête est **refusée** :

```text
InvalidRequest: ... Cannot execute this query as it might involve data filtering and thus may have unpredictable performance. If you want to execute this query despite the performance unpredictability, use ALLOW FILTERING
```

Le message signifie que la requête impliquerait de lire puis de filtrer des données, avec des performances imprévisibles ; pour l'exécuter malgré tout, il faut ajouter `ALLOW FILTERING`.

Trois solutions, à comparer :

```cql
SELECT client_id, nom FROM clients WHERE ville = 'Lyon' ALLOW FILTERING;
```
```cql
CREATE INDEX IF NOT EXISTS clients_ville ON clients (ville) USING 'sai';
```
```cql
SELECT client_id, nom FROM clients WHERE ville = 'Lyon';
```

**Ligne par ligne**

- `SELECT … WHERE ville = 'Lyon' ALLOW FILTERING;` (solution 1) : vous acceptez explicitement le coût. Cassandra lit **toute** la table et ne garde que les lignes de Lyon. Retour : 11 lignes, dans l'ordre des jetons de partition, donc en apparence au hasard et pas par `client_id`. C'est acceptable sur 50 lignes, pas sur une table de plusieurs millions de lignes répartie sur plusieurs nœuds.
- `CREATE INDEX IF NOT EXISTS clients_ville ON clients (ville) USING 'sai';` (solution 2) : crée un index secondaire nommé `clients_ville` sur la colonne `ville`. `USING 'sai'` choisit le type *Storage-Attached Index* (Cassandra 5) ; sans cette option, Cassandra créerait un index secondaire de l'ancien type. Chaque nœud indexe ses propres données, et l'index des lignes existantes est construit en tâche de fond. `IF NOT EXISTS` évite une erreur si l'index existe déjà. Retour : rien (cqlsh n'affiche rien quand l'instruction réussit).
- `SELECT client_id, nom FROM clients WHERE ville = 'Lyon';` : la requête refusée tout à l'heure est maintenant acceptée, car Cassandra peut s'appuyer sur l'index. Retour : 11 lignes, toujours pas triées par `client_id`.

La troisième solution, la plus « Cassandra », est une table dédiée `clients_par_ville` avec `PRIMARY KEY ((ville), client_id)`, alimentée par l'application en même temps que `clients`.

Dans cette clé primaire, `(ville)` est la **clé de partition** : tous les clients d'une même ville sont rangés ensemble, sur les mêmes nœuds. `client_id` est la **colonne de regroupement** : elle distingue les clients d'une même ville et les range par identifiant croissant. La requête `SELECT client_id, nom FROM clients_par_ville WHERE ville = 'Lyon';` lit alors une seule partition, sans filtre ni index. En contrepartie, les données sont **dupliquées** : chaque écriture d'un client doit mettre à jour les deux tables.

```cql
exit
```

`exit` ferme `cqlsh` et revient au terminal bash.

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
