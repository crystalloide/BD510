## BD510 – HL2 : Redis, clé-valeur et structures de données

> **Chapitre 2 – Caractéristiques NoSQL** (diapositives 29, 35 et 57 du support v1.1)
> Démarrage : `lab HL2` (Redis seul) – Durée : **20 min**
> Blocs `redis` → session `redis-cli` ouverte avec la commande `rcli` (authentification automatique).

## Objectifs

- Manipuler les opérations de base d'un entrepôt clé-valeur : lire, écrire, supprimer **par la clé**.
- Utiliser l'expiration (TTL) et les structures typées de Redis (hash, ensemble trié).
- Constater qu'on ne peut pas **chercher par contenu** sans index construit par l'application.

---

## Démarrage (1 min)

```bash
lab HL2
```

Résultat attendu : `bd510-redis` *(healthy)*. Les moteurs d'un hand-lab précédent sont arrêtés ; leurs données restent dans les volumes Docker.

---

## Partie A – Chaînes et compteurs (4 min)

```bash
rcli
```

```redis
SET client:42:nom "Durand"
GET client:42:nom
INCR compteur:visites
INCRBY compteur:visites 10
GET compteur:visites
TYPE compteur:visites
OBJECT ENCODING compteur:visites
DEL client:42:nom
EXISTS client:42:nom
```

Résultat attendu : `"11"`, type `string`, encodage `int` (Redis stocke l'entier tel quel), puis `(integer) 0` après le `DEL`. `INCR` est **atomique** : deux clients qui incrémentent en même temps ne perdent aucune visite.

---

## Partie B – Expiration : une session de 20 secondes (3 min)

```redis
SET session:8f2a '{"user": 42, "panier": ["Clavier"]}' EX 20
TTL session:8f2a
GET session:8f2a
```

Attendez 20 secondes, puis :

```redis
GET session:8f2a
TTL session:8f2a
```

Résultat attendu : `(nil)` et `(integer) -2` (clé disparue). C'est le mécanisme des caches et des sessions web.

---

## Partie C – Hash et classement (5 min)

```redis
HSET client:42 nom Durand prenom Marie ville Lyon segment pro
HGET client:42 ville
HGETALL client:42
HINCRBY client:42 commandes 1

ZADD classement 120 client:42 300 client:7 45 client:13
ZINCRBY classement 200 client:42
ZREVRANGE classement 0 2 WITHSCORES
```

Résultat attendu : `client:42` passe en tête avec 320, devant `client:7` (300) et `client:13` (45). L'ensemble trié est maintenu trié à chaque écriture : le classement se lit sans calcul.

---

## Partie D – Chercher par contenu ? (6 min)

Ajoutez deux clients :

```redis
HSET client:7 nom Martin prenom Thomas ville Paris
HSET client:13 nom Simon prenom Jade ville Lyon
```

**Question** : comment obtenir « tous les clients de Lyon » ? Redis ne sait lire qu'à partir d'une clé. Il faut parcourir les clés puis lire chaque hash :

```redis
SCAN 0 MATCH client:* COUNT 100
```

Dans un terminal **bash** (hors `redis-cli`) :

```bash
for k in $(rcli --scan --pattern 'client:*'); do
  [ "$(rcli HGET "$k" ville)" = "Lyon" ] && echo "$k"
done
```

C'est un **parcours complet** : acceptable sur 3 clés, pas sur 10 millions. La solution clé-valeur : un **index maintenu par l'application**, mis à jour dans la même transaction que la donnée.

```redis
SADD ville:Lyon client:42 client:13
MULTI
HSET client:99 nom Petit prenom Paul ville Lyon
SADD ville:Lyon client:99
EXEC
SMEMBERS ville:Lyon
```

Résultat attendu : `client:42`, `client:13`, `client:99`.

---

## Partie E – Bonus Redis 8 : le moteur de requêtes intégré (2 min)

Redis 8 intègre l'ancien module de recherche : il sait indexer le **contenu** des hash.

```redis
FT.CREATE idx:clients ON HASH PREFIX 1 client: SCHEMA ville TAG nom TEXT
FT.SEARCH idx:clients "@ville:{Lyon}" RETURN 2 nom ville
```

Si la réponse est `ERR unknown command 'FT.CREATE'`, l'image utilisée ne charge pas le moteur de requêtes : passez cette partie.

Quittez avec `exit`.

## Questions

1. Pourquoi a-t-on écrit `client:42` plutôt que `42` comme clé ?
2. Que se passe-t-il pour l'index `ville:Lyon` si un client déménage et que l'application oublie de le mettre à jour ?

## Solution

1. Le nom de clé porte le modèle : le préfixe donne le type d'objet, permet de parcourir une famille de clés (`SCAN MATCH client:*`) et évite les collisions entre objets de types différents.
2. L'index devient faux : le client apparaît encore à Lyon. Dans un entrepôt clé-valeur, la cohérence des index secondaires est à la charge de l'application (transaction `MULTI`/`EXEC`, script Lua ou fonction), sauf à utiliser un moteur de requêtes intégré comme celui de Redis 8.

## Récapitulatif

- [x] Accès par la clé, compteurs atomiques, expiration (TTL)
- [x] Hash et ensembles triés : des structures prêtes à l'emploi
- [x] Recherche par contenu : parcours complet ou index géré par l'application
