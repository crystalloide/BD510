## BD510 – HL7b : comparer les moteurs (2/2) – Neo4j, Elasticsearch

> **Chapitre 3 – Principaux acteurs** (diapositives 64 à 67 et 71 à 73 du support v1.1)
> Prérequis : HL7a terminé – Démarrage : `lab HL7b` (Neo4j, Elasticsearch) – Durée : **25 min + 5 min de restitution**
> Blocs `cypher` → `cyp` (cypher-shell) ; blocs `bash` → terminal Ubuntu (fonction `es`).

## Objectifs

- Compléter la grille de HL7a pour **Neo4j** et **Elasticsearch** (R1, R2, R3).
- Exploiter la force propre de chaque moteur : le **parcours de relations** (« ils ont aussi acheté ») et la **recherche tolérante aux fautes**.

### Lire les réponses

| Outil | Ce qu'on voit |
|---|---|
| `cypher-shell` | Un tableau : une colonne par expression du `RETURN`, une ligne par résultat, puis le nombre de lignes et le temps d'exécution. Une requête n'est exécutée qu'au `;` final : elle peut tenir sur plusieurs lignes. Les commandes qui commencent par `:` (comme `:exit`) appartiennent au client, pas au langage Cypher. |
| `es` (Elasticsearch) | Une réponse JSON. Le paramètre `filter_path` ne garde que les parties utiles de la réponse ; l'option `-d` envoie un corps de requête JSON. |

---

## Partie A – Démarrer les deux moteurs et charger les données (4 min)

```bash
lab HL7b
~/BD510/scripts/load-hl7.sh neo4j elasticsearch
```

**Ligne par ligne**

- `lab HL7b` : démarre `bd510-neo4j` et `bd510-elasticsearch` et arrête Redis, MongoDB et Cassandra : la grille de HL7a est déjà remplie pour eux.
- `~/BD510/scripts/load-hl7.sh neo4j elasticsearch` : charge le même jeu de données (clients, commandes, produits) dans les deux moteurs nommés en arguments, chacun selon son propre modèle : un graphe pour Neo4j, des documents JSON pour Elasticsearch.

Résultat attendu : nœuds `Client` 50, `Commande` 300, `Produit` 20 ; `{"errors":false}` deux fois ; `{"count":50}` clients et `{"count":300}` commandes.

- Les trois nombres de nœuds sont le comptage, par étiquette, de ce qui a été créé dans Neo4j.
- `{"errors":false}` est la réponse de l'API de chargement en masse d'Elasticsearch (`_bulk`), une fois par index (`clients`, `commandes`) : aucun document n'a été rejeté.
- `{"count":…}` est la réponse de l'API `_count` : le nombre de documents présents dans chaque index.

Modèle du graphe : `(:Client)-[:A_PASSE]->(:Commande)-[:CONTIENT]->(:Produit)`. 

Côté Elasticsearch, il n'y a pas de relation : chaque document de l'index `commandes` recopie l'identifiant du client (`client_id`) et le nom du produit (`produit`). 

On dit que les données sont **dénormalisées**.

---

## Partie B – Neo4j (11 min)

```bash
cyp
```

`cyp` ouvre `cypher-shell`, le client en ligne de commande de Neo4j, déjà connecté et authentifié. 

L'invite est du type `neo4j@neo4j>` (utilisateur@base).

```cypher
MATCH (c:Client {id: 42}) RETURN c.prenom, c.nom, c.ville;
```
```cypher
MATCH (c:Client {ville: 'Lyon'}) RETURN c.id, c.nom ORDER BY c.id;
```
```cypher
MATCH (c:Client {id: 42})-[:A_PASSE]->(o:Commande)-[:CONTIENT]->(p:Produit)
RETURN o.id, o.date, p.nom, o.montant ORDER BY o.date;
```

**Ligne par ligne**

- `MATCH (c:Client {id: 42}) RETURN c.prenom, c.nom, c.ville;` (R1) : `MATCH` décrit un motif à trouver dans le graphe. Ici, c'est un nœud étiqueté `Client` dont la propriété `id` vaut 42, désigné par la variable `c`. `RETURN` renvoie trois de ses propriétés. Une contrainte d'unicité sur `id` crée un index : Neo4j accède au nœud directement, sans parcourir les autres clients. Retour : un tableau de trois colonnes et une ligne. La valeur est typée : `{id: 42}` (entier) ne trouverait pas un `id` stocké sous forme de chaîne `'42'`.
- `MATCH (c:Client {ville: 'Lyon'}) RETURN c.id, c.nom ORDER BY c.id;` (R2) : cherche tous les clients dont la propriété `ville` vaut `Lyon` et les trie par identifiant (`ORDER BY`). Retour : une ligne par client lyonnais. Il n'existe pas encore d'index sur `ville` : Neo4j examine chaque nœud `Client` (voir le plan ci-dessous).
- `MATCH (c:Client {id: 42})-[:A_PASSE]->(o:Commande)-[:CONTIENT]->(p:Produit)` (R3) : le motif part du client 42, suit les relations `A_PASSE` vers ses commandes (`o`), puis les relations `CONTIENT` vers les produits (`p`). Les flèches indiquent le sens des relations.
- `RETURN o.id, o.date, p.nom, o.montant ORDER BY o.date;` : renvoie une ligne par couple commande/produit, triée par date de commande. Aucune jointure n'est calculée : chaque nœud connaît directement ses relations.

R2 parcourt tous les nœuds `Client` : 

```cypher
EXPLAIN MATCH (c:Client {ville: 'Lyon'}) RETURN c.id;
```

**Ligne par ligne**

- `EXPLAIN …` : affiche le plan d'exécution choisi par Neo4j **sans exécuter** la requête (aucune donnée n'est lue ni renvoyée). Un plan se lit de bas en haut : `NodeByLabelScan` lit tous les nœuds `Client`, `Filter` garde ceux dont `ville = 'Lyon'`, puis `Projection` et `ProduceResults` construisent le résultat. Dans la colonne des détails, la valeur `'Lyon'` apparaît sous la forme d'un paramètre (`$autostring_0`) : Neo4j remplace les valeurs littérales par des paramètres pour pouvoir réutiliser le plan mis en cache.

Créez un index et re-vérifiez le plan :

```cypher
CREATE INDEX client_ville IF NOT EXISTS FOR (c:Client) ON (c.ville);
```
```cypher
EXPLAIN MATCH (c:Client {ville: 'Lyon'}) RETURN c.id;
```

**Ligne par ligne**

- `CREATE INDEX client_ville IF NOT EXISTS FOR (c:Client) ON (c.ville);` : crée un index nommé `client_ville` sur la propriété `ville` des nœuds `Client`. Sans type précisé, Neo4j crée un index de type *range*, adapté aux égalités et aux intervalles. `IF NOT EXISTS` évite une erreur si l'index existe déjà. Retour : aucune ligne. L'index est construit en tâche de fond : il est `POPULATING` puis `ONLINE`, et le planificateur ne l'utilise qu'une fois `ONLINE` (immédiat sur 50 nœuds ; `SHOW INDEXES;` affiche l'état).
- `EXPLAIN MATCH (c:Client {ville: 'Lyon'}) RETURN c.id;` : le même plan, recalculé maintenant que l'index existe.

Résultat attendu : l'opérateur `NodeIndexSeek` remplace `NodeByLabelScan`. Le `Filter` disparaît aussi, car l'index renvoie directement les nœuds dont `ville = 'Lyon'`.

La requête qu'aucun autre moteur ne sait faire simplement, **« ils ont aussi acheté »** :

```cypher
PROFILE
MATCH (c:Client {id: 42})-[:A_PASSE]->(:Commande)-[:CONTIENT]->(p:Produit)
      <-[:CONTIENT]-(:Commande)<-[:A_PASSE]-(autre:Client)
      -[:A_PASSE]->(:Commande)-[:CONTIENT]->(reco:Produit)
WHERE autre <> c
  AND NOT EXISTS { (c)-[:A_PASSE]->(:Commande)-[:CONTIENT]->(reco) }
RETURN reco.nom AS produit, count(DISTINCT autre) AS clients
ORDER BY clients DESC, produit LIMIT 5;
```

**Ligne par ligne**

- `PROFILE` : contrairement à `EXPLAIN`, **exécute** la requête, puis affiche le résultat et le plan avec les chiffres réels : nombre de lignes produites (`Rows`) et nombre d'accès à la base (`DB Hits`) pour chaque opérateur.
- `MATCH (c:Client {id: 42})-[:A_PASSE]->(:Commande)-[:CONTIENT]->(p:Produit)` : premier saut, les produits `p` achetés par le client 42. Les nœuds `Commande` n'ont pas de variable : ils servent seulement de passage.
- `<-[:CONTIENT]-(:Commande)<-[:A_PASSE]-(autre:Client)` : on remonte les relations à contre-sens, depuis ces produits vers les autres commandes qui les contiennent, puis vers les clients qui ont passé ces commandes (`autre`).
- `-[:A_PASSE]->(:Commande)-[:CONTIENT]->(reco:Produit)` : depuis ces autres clients, on redescend vers tous les produits qu'ils ont achetés : ce sont les candidats à la recommandation (`reco`).
- `WHERE autre <> c` : exclut le client 42 lui-même. Dans un même `MATCH`, Cypher ne parcourt jamais deux fois la même relation, mais il peut repasser par le même nœud : sans ce filtre, le client 42 ferait partie des « autres » clients s'il a acheté le même produit dans deux commandes.
- `AND NOT EXISTS { (c)-[:A_PASSE]->(:Commande)-[:CONTIENT]->(reco) }` : sous-requête d'existence qui écarte les produits que le client 42 possède déjà ; recommander ce qu'il a déjà acheté n'aurait pas d'intérêt.
- `RETURN reco.nom AS produit, count(DISTINCT autre) AS clients` : regroupe par produit recommandé (la clé de regroupement est implicite : c'est l'expression non agrégée `reco.nom`) et compte, pour chacun, le nombre de clients différents qui l'ont acheté. `AS` renomme les colonnes.
- `ORDER BY clients DESC, produit LIMIT 5;` : trie par nombre de clients décroissant, puis par nom de produit en cas d'égalité, et garde les cinq premiers.

Résultat attendu : cinq produits recommandés au client 42, et un plan qui part du client 42 (trouvé par l'index de sa contrainte d'unicité) puis suit les relations étape par étape (opérateurs `Expand`), **sans jointure**. Le détail des opérateurs peut varier selon la version de Neo4j.

On sort : 

```cypher
:exit
```

`:exit` ferme `cypher-shell` et revient au terminal bash. C'est une commande du client : elle ne prend pas de `;`.

Pour afficher le login / mot de passe à l'URL NEO4J : 

```bash
cat ~/BD510/docker/.env | grep NEO4J
```

`cat` affiche le fichier `.env` de Docker Compose, qui contient les variables (dont les mots de passe) transmises aux conteneurs ; `grep NEO4J` ne garde que les lignes qui contiennent `NEO4J`.

ou :

```bash
bd510_passwords
```

`bd510_passwords`, une commande fournie par l'environnement du lab, affiche les identifiants de connexion des moteurs.

> Interface graphique : <http://localhost:7474> dans le navigateur de la VM (utilisateur `neo4j`, mot de passe donné par `bd510_passwords`). Lancez `MATCH p=(:Client {id: 42})-[*1..2]->() RETURN p` pour voir le voisinage du client.
>
> Dans cette requête, `[*1..2]` suit des relations de n'importe quel type, dans le sens de la flèche, sur 1 à 2 sauts : le client, ses commandes, puis les produits de ces commandes. `p=` nomme le chemin complet, que Neo4j Browser dessine sous forme de graphe.

---

## Partie C – Elasticsearch (11 min)

La fonction `es` (définie dans l'environnement du lab) envoie avec `curl` une requête HTTP à l'API REST d'Elasticsearch, authentification comprise : `es MÉTHODE CHEMIN [options curl]`.

```bash
es GET '/clients/_doc/42?filter_path=_source'
```
```bash
es GET '/clients/_search?q=ville:lyon&size=20&filter_path=hits.total.value,hits.hits._source.client_id'
```
```bash
es POST '/commandes/_search?filter_path=hits.total.value,hits.hits._source' -d '{
  "query": {"term": {"client_id": 42}},
  "sort": [{"date": "asc"}],
  "_source": ["commande_id", "date", "produit", "montant"]}'
```

**Ligne par ligne**

- `es GET '/clients/_doc/42?filter_path=_source'` (R1) : lit directement le document d'identifiant `42` dans l'index `clients`, sans recherche. `filter_path=_source` ne garde que le document JSON d'origine. Retour : `{"_source":{…}}` avec les champs du client 42. Les apostrophes empêchent bash d'interpréter les caractères spéciaux du chemin (`?`, `&`).
- `es GET '/clients/_search?q=ville:lyon&size=20&filter_path=…'` (R2) : recherche « simple » où la requête est passée dans l'URL (`q=`, syntaxe *query string* : `champ:valeur`). `lyon` en minuscules trouve `Lyon` parce que le champ `ville` est un champ texte analysé, mis en minuscules à l'indexation. `size=20` renvoie jusqu'à 20 résultats (10 par défaut). Le `filter_path` ne garde que le nombre total de résultats (`hits.total.value`) et le `client_id` de chacun. Retour : `{"hits":{"total":{"value":…},"hits":[{"_source":{"client_id":…}}, …]}}`. Les résultats sont classés par pertinence, pas par identifiant.
- `es POST '/commandes/_search?filter_path=…' -d '{…}'` (R3) : recherche dont la requête est décrite en JSON dans le corps (*Query DSL*). On utilise `POST` parce que certains outils n'envoient pas de corps avec `GET`.
  - `"query": {"term": {"client_id": 42}}` : la requête `term` cherche une valeur **exacte**, sans analyse, ici sur l'identifiant du client recopié dans chaque commande.
  - `"sort": [{"date": "asc"}]` : trie les commandes par date croissante au lieu de les trier par pertinence.
  - `"_source": [ … ]` : ne renvoie que quatre champs de chaque document.

  Retour : le nombre de commandes du client 42, puis ces commandes dans l'ordre chronologique.

La force propre du moteur de recherche : l'**analyse du texte** et la **pertinence**.

```bash
es POST /_analyze -d '{"analyzer": "french", "text": "Les commandes livrées à Lyon"}' | jq -c '[.tokens[].token]'
```
```bash
es POST '/clients/_search?filter_path=hits.hits._source.nom,hits.hits._score' -d '{
  "query": {"match": {"ville": {"query": "Lyonn", "fuzziness": "AUTO"}}}, "size": 3}'
```
```bash
es POST '/commandes/_search?filter_path=hits.hits._source.produit,hits.hits._score' -d '{
  "query": {"match": {"produit": "écrans"}}, "size": 3}'
```

**Ligne par ligne**

- `es POST /_analyze -d '{"analyzer": "french", …}'` : montre ce que l'analyseur `french` fait d'un texte, sans rien indexer. Il découpe la phrase en mots, les met en minuscules, supprime les mots vides du français (« les », « à ») et réduit chaque mot à une racine (sans pluriel, sans accents). Ces racines ne sont pas forcément des mots français : elles servent seulement à faire correspondre les différentes formes d'un même mot.
- `| jq -c '[.tokens[].token]'` : `jq` extrait de la réponse JSON le seul texte de chaque jeton (`token`) et l'affiche sur une ligne (`-c`). Retour : une liste de trois jetons, issus de « commandes », « livrées » et « Lyon ».
- `"query": {"match": {"ville": {"query": "Lyonn", "fuzziness": "AUTO"}}}, "size": 3` : la requête `match` analyse le texte cherché avec l'analyseur du champ, puis le compare à l'index. `fuzziness: AUTO` tolère des fautes selon la longueur du mot : aucune faute jusqu'à 2 caractères, une faute (lettre ajoutée, supprimée, remplacée ou deux lettres inversées) de 3 à 5 caractères, deux au-delà. « lyonn » (5 caractères) est à une faute de « lyon ». `size: 3` garde les trois meilleurs résultats. Retour : trois clients avec leur `nom` et leur `_score`.
- `"query": {"match": {"produit": "écrans"}}, "size": 3` : le texte « écrans » passe par l'analyseur du champ `produit`, qui applique les règles du français. Le pluriel, l'accent et la majuscule disparaissent, donc la racine obtenue est la même que celle de « Écran » dans les documents. Retour : les trois commandes les plus pertinentes, avec le `produit` et le `_score`.

Résultat attendu : les mots vides (« les », « à ») disparaissent et les mots sont réduits à leur racine ; « Lyonn » (faute de frappe) trouve les clients de Lyon ; « écrans » trouve « Écran 27 pouces » malgré le pluriel et la majuscule. Chaque résultat porte un **score** de pertinence (BM25) : il augmente quand les mots cherchés sont rares dans l'index, répétés dans le document et présents dans un champ court.

---

## Partie D – Restitution collective (5 min)

Complétez la grille de HL7a pour les deux moteurs, puis comparez avec la solution.

## Solution

| Requête | Neo4j | Elasticsearch |
|---|---|---|
| R1 – client 42 | **Oui, simple** : contrainte d'unicité sur `id`, donc index | **Oui, simple** : `GET /clients/_doc/42` (identifiant du document) |
| R2 – clients de Lyon | **Oui**, index conseillé (`NodeIndexSeek`) | **Oui, simple** : tout champ est indexé (index inversé) |
| R3 – commandes du client 42 | **Oui, simple** : parcours de la relation `A_PASSE` | **Oui** : requête `term` sur `client_id` (dénormalisé dans chaque commande) |
| Force propre | Parcours de relations à plusieurs sauts (recommandation) | Recherche plein texte, tolérance aux fautes, pertinence |

**Conclusion générale (HL7a + HL7b)** : aucun moteur n'est le meilleur partout. Redis et Cassandra répondent vite **aux requêtes prévues par le modèle** ; MongoDB et Elasticsearch acceptent des requêtes plus libres ; Neo4j excelle quand la question porte sur les **relations**. Le choix du moteur part donc des requêtes à servir (diapositives des critères et de l'arbre de décision).
