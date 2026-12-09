## BD510 – HL7b : comparer les moteurs (2/2) – Neo4j, Elasticsearch

> **Chapitre 3 – Principaux acteurs** (diapositives 64 à 67 et 71 à 73 du support v1.1)
> Prérequis : HL7a terminé – Démarrage : `lab HL7b` (Neo4j, Elasticsearch) – Durée : **25 min + 5 min de restitution**
> Blocs `cypher` → `cyp` (cypher-shell) ; blocs `bash` → terminal Ubuntu (fonction `es`).

## Objectifs

- Compléter la grille de HL7a pour **Neo4j** et **Elasticsearch** (R1, R2, R3).
- Exploiter la force propre de chaque moteur : le **parcours de relations** (« ils ont aussi acheté ») et la **recherche tolérante aux fautes**.

---

## Partie A – Démarrer les deux moteurs et charger les données (4 min)

```bash
lab HL7b
~/BD510/scripts/load-hl7.sh neo4j elasticsearch
```

`lab HL7b` démarre `bd510-neo4j` et `bd510-elasticsearch` et arrête Redis, MongoDB et Cassandra : la grille de HL7a est déjà remplie pour eux.

Résultat attendu : nœuds `Client` 50, `Commande` 300, `Produit` 20 ; `{"errors":false}` deux fois ; `{"count":50}` clients et `{"count":300}` commandes.

Modèle du graphe : `(:Client)-[:A_PASSE]->(:Commande)-[:CONTIENT]->(:Produit)`.

---

## Partie B – Neo4j (11 min)

```bash
cyp
```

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

R2 parcourt tous les nœuds `Client` : 

```cypher
EXPLAIN MATCH (c:Client {ville: 'Lyon'}) RETURN c.id;
```

Créez un index et re-vérifiez le plan :

```cypher
CREATE INDEX client_ville IF NOT EXISTS FOR (c:Client) ON (c.ville);
```
```cypher
EXPLAIN MATCH (c:Client {ville: 'Lyon'}) RETURN c.id;
```

Résultat attendu : l'opérateur `NodeIndexSeek` remplace `NodeByLabelScan`.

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

Résultat attendu : cinq produits recommandés au client 42, et un plan dont chaque étape suit des relations (`Expand`), **sans jointure** ni index. Quittez avec `:exit`.

On sort : 

```cypher
:exit
```

Pour afficher le login / mot de passe à l'URL NEO4J : 

```bash
cat ~/BD510/docker/.env | grep NEO4J
```

ou :

```bash
bd510_passwords
```

> Interface graphique : <http://localhost:7474> dans le navigateur de la VM (utilisateur `neo4j`, mot de passe donné par `bd510_passwords`). Lancez `MATCH p=(:Client {id: 42})-[*1..2]->() RETURN p` pour voir le voisinage du client.


---

## Partie C – Elasticsearch (11 min)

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

Résultat attendu : les mots vides (« les », « à ») disparaissent et les mots sont réduits à leur racine ; « Lyonn » (faute de frappe) trouve les clients de Lyon ; « écrans » trouve « Écran 27 pouces » malgré le pluriel et la majuscule. Chaque résultat porte un **score** de pertinence (BM25).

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
