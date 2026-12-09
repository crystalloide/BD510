## BD510 – HL3 : MongoDB, documents, index et pilote Python

> **Chapitre 2 – Caractéristiques NoSQL** (diapositives 30, 36, 39, 59 et 82 du support v1.1)
> Prérequis : environnement `~/BD510/.venv` (HL00) – Démarrage : `lab HL3` (MongoDB seul) – Durée : **25 min**
> Blocs `js` → session `mongosh` ouverte avec la commande `msh` (base `bd510`).

## Objectifs

- Stocker un **agrégat** complet (une commande avec son client et ses lignes) dans un document JSON.
- Interroger des champs **imbriqués** et des **tableaux**, accepter des documents hétérogènes.
- Mesurer l'effet d'un **index** avec `explain` : `COLLSCAN` puis `IXSCAN`.
- Exécuter la même requête depuis un **langage classique** (Python, pilote `pymongo`).

---

## Démarrage (1 min)

```bash
lab HL3
```

Résultat attendu : `bd510-mongo` *(healthy)*. Les moteurs d'un hand-lab précédent sont arrêtés ; leurs données restent dans les volumes Docker.

---

## Partie A – Documents imbriqués et hétérogènes (5 min)

```bash
msh
```

```js
db.commandes.drop()
```
```js
db.commandes.insertMany([
  { _id: 101, date: ISODate("2026-11-02"), statut: "validée",
    client: { id: 42, nom: "Durand", ville: "Lyon" },
    lignes: [ { produit: "Clavier", qte: 1, prix: 49.9 }, { produit: "Souris", qte: 2, prix: 19.9 } ],
    total: 89.7 },
  { _id: 102, date: ISODate("2026-11-09"), statut: "validée",
    client: { id: 42, nom: "Durand", ville: "Lyon" },
    lignes: [ { produit: "Écran 27 pouces", qte: 1, prix: 249 } ], total: 249 },
  { _id: 103, date: ISODate("2026-11-10"), statut: "annulée",
    client: { id: 7, nom: "Martin", ville: "Paris" },
    lignes: [ { produit: "Câble USB-C", qte: 3, prix: 9.9 } ], total: 29.7,
    coupon: "NOEL26" }
])
```

Le troisième document a un champ `coupon` que les autres n'ont pas : aucune modification de schéma n'est nécessaire.

---

## Partie B – Interroger (5 min)

```js
db.commandes.find()
```
```js
db.commandes.find({ "client.ville": "Lyon" }, { total: 1 })
```
```js
db.commandes.find({ "lignes.produit": "Souris" }, { _id: 1 })
```
```js
db.commandes.find({ coupon: { $exists: true } }, { _id: 1, coupon: 1 })
```
```js
db.commandes.aggregate([
  { $match: { statut: "validée" } },
  { $group: { _id: "$client.ville", ca: { $sum: "$total" } } }
])
```

Résultat attendu : commandes 101 et 102 ; commande 101 (recherche **dans un tableau**) ; commande 103 ; `{ _id: 'Lyon', ca: 338.7 }`. Une seule lecture rapporte la commande complète : **pas de jointure**.

---

## Partie C – Index et plan d'exécution (8 min)

Ajoutez 50 000 commandes pour que l'index ait un effet mesurable :

```js
const villes = ["Lyon", "Paris", "Lille", "Nantes", "Bordeaux", "Toulouse", "Rennes", "Nice"];
const docs = [];
for (let i = 1; i <= 50000; i++) {
  docs.push({ _id: 1000 + i, statut: i % 10 ? "validée" : "annulée",
              client: { id: i % 500, ville: villes[i % 8] }, total: (i % 300) + 0.5 });
}
db.commandes.insertMany(docs).insertedIds.length
```

Une petite fonction pour résumer le plan d'exécution :

```js
function plan(filtre) {
  const e = db.commandes.find(filtre).explain("executionStats");
  return {
    etapes: JSON.stringify(e.queryPlanner.winningPlan).match(/"stage":"\w+"/g),
    documentsExamines: e.executionStats.totalDocsExamined,
    clesExaminees: e.executionStats.totalKeysExamined,
    renvoyes: e.executionStats.nReturned
  };
}
const query = { "client.ville": "Lille", total: { $gt: 290 } };
plan(query)
```

Résultat attendu : étape `COLLSCAN`, **50 003** documents examinés pour **249** renvoyés.

Créez un index composé (égalité d'abord, intervalle ensuite) et recommencez :

```js
db.commandes.createIndex({ "client.ville": 1, total: 1 })
plan(query)
```

Résultat attendu : étapes `FETCH` et `IXSCAN`, **249** documents examinés pour 249 renvoyés.

---

## Partie D – La même requête en Python (4 min)

Dans un terminal **bash** :

Si besoin : 
```bash
sudo apt install python3.12-venv
```

```bash
python3 -m venv ~/BD510/.venv && ~/BD510/.venv/bin/pip install pymongo
```

```bash
~/BD510/.venv/bin/python ~/BD510/scripts/hl3_requete.py Lille 290
```

Résultat attendu :

```text
Commandes de Lille dont le total depasse 290.0 : 249
   {'_id': ..., 'total': 299.5}
   ...
Etapes du plan retenu : FETCH <- IXSCAN
```

Ouvrez le script (`cat ~/BD510/scripts/hl3_requete.py`) : le filtre Python est **le même document** que dans `mongosh`. Le pilote gère la connexion, l'authentification (`authSource=admin`) et la découverte du serveur.

---

## Partie E – Référencer plutôt qu'imbriquer (3 min)

Dans `mongosh` :
```bash
msh
```

```js
db.clients.insertMany([{ _id: 42, nom: "Durand", ville: "Lyon" }, { _id: 7, nom: "Martin", ville: "Paris" }])
```
```js
db.commandes_ref.insertMany([{ _id: 201, client_id: 42, total: 89.7 }, { _id: 202, client_id: 7, total: 29.7 }])
```
```js
db.commandes_ref.aggregate([
  { $lookup: { from: "clients", localField: "client_id", foreignField: "_id", as: "client" } },
  { $unwind: "$client" },
  { $project: { total: 1, "client.nom": 1 } }
])
```

Le `$lookup` fonctionne, mais c'est une jointure au moment de la lecture : à réserver aux données partagées ou qui changent souvent.

Nettoyage : `db.commandes_ref.drop(); db.clients.drop()` puis `exit`.

## Questions

1. Pourquoi l'index commence-t-il par `client.ville` et non par `total` ?
2. Le nom du client est copié dans chaque commande : quel est le prix de cette duplication ?

## Solution

1. Règle **ESR** (égalité, tri, intervalle) : le champ comparé par égalité en tête restreint l'index à une seule ville, puis l'intervalle sur `total` se lit dans l'ordre de l'index. Dans l'ordre inverse, l'index parcourrait toutes les villes pour chaque total.
2. Si le client change de nom, il faut mettre à jour toutes ses commandes. On l'accepte quand la donnée change rarement ou qu'il faut garder sa valeur au moment de la commande (adresse de livraison, prix).

## Récapitulatif

- [x] Un document = un agrégat lu en un seul accès, structure libre
- [x] Requêtes sur champs imbriqués, tableaux et agrégation
- [x] `COLLSCAN` → `IXSCAN` : 50 003 puis 249 documents examinés
- [x] Même requête depuis Python : le pilote est l'interface depuis les langages classiques
