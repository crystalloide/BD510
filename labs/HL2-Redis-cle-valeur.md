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

> **Remarque** : les retours indiqués dans ce hand-lab supposent une première exécution sur une base Redis vide. Si les données Redis ont été conservées d'une exécution précédente, les valeurs diffèrent : le compteur repart de sa dernière valeur (`22` au lieu de `11`), `HSET` renvoie `0` pour les champs déjà présents et `FT.CREATE` répond `Index already exists`.

### Lire les réponses de redis-cli

| Affichage | Signification |
|---|---|
| `OK` | La commande a réussi (réponse de statut). |
| `"Durand"` | Une chaîne de caractères (les guillemets ne font pas partie de la valeur). |
| `(integer) 3` | Un nombre entier, souvent un nombre d'éléments créés, supprimés ou trouvés. |
| `(nil)` | Aucune valeur : la clé ou le champ n'existe pas. |
| `1) … 2) …` | Une liste de réponses, numérotée par redis-cli. |
| `(error) …` | La commande a été refusée ; le message indique pourquoi. |

---

## Partie A – Chaînes et compteurs (4 min)

```bash
rcli
```

`rcli` ouvre une session interactive `redis-cli` connectée au conteneur `bd510-redis`, déjà authentifiée. L'invite `redis-cli` s'affiche (du type `127.0.0.1:6379>`) : les commandes suivantes se tapent à cette invite.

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

**Ligne par ligne**

- `SET client:42:nom "Durand"` : écrit la valeur `Durand` sous la clé `client:42:nom`. Si la clé existe déjà, sa valeur est écrasée. Le nom suit la convention `objet:identifiant:attribut`, mais pour Redis ce n'est qu'une chaîne : les `:` n'ont aucun sens particulier. Retour : `OK`.
- `GET client:42:nom` : lit la valeur associée à la clé. C'est l'accès de base d'un entrepôt clé-valeur, en temps constant. Retour : `"Durand"`.
- `INCR compteur:visites` : ajoute 1 à l'entier stocké sous la clé. La clé n'existe pas encore : Redis la crée avec la valeur 0, puis l'incrémente. Retour : `(integer) 1`.
- `INCRBY compteur:visites 10` : même opération avec un pas de 10. Retour : `(integer) 11`.
- `GET compteur:visites` : relit la valeur. Redis n'a pas de type « entier » visible : la valeur est une chaîne que `INCR` interprète comme un entier 64 bits signé. Retour : `"11"`, entre guillemets puisque c'est une chaîne.
- `TYPE compteur:visites` : affiche le type de donnée de la clé tel que l'utilisateur le manipule. Retour : `string`.
- `OBJECT ENCODING compteur:visites` : affiche la représentation interne choisie par Redis. Une chaîne qui contient un entier est stockée directement sous forme d'entier, ce qui économise de la mémoire. Retour : `"int"`.
- `DEL client:42:nom` : supprime la clé et sa valeur. Retour : `(integer) 1`, le nombre de clés supprimées.
- `EXISTS client:42:nom` : vérifie si la clé existe. Retour : `(integer) 0` (elle aurait renvoyé `1` avant le `DEL`).

Résultat attendu : `"11"`, type `string`, encodage `int` (Redis stocke l'entier tel quel), puis `(integer) 0` après le `DEL`. `INCR` est **atomique** : Redis exécute les commandes une par une, sans les entrelacer, donc deux clients qui incrémentent en même temps ne perdent aucune visite. Une application qui lirait la valeur, ajouterait 1 puis la réécrirait pourrait au contraire perdre des incréments.

---

## Partie B – Expiration : une session de 20 secondes (3 min)

```redis
SET session:8f2a '{"user": 42, "panier": ["Clavier"]}' EX 20
TTL session:8f2a
GET session:8f2a
```

**Ligne par ligne**

- `SET session:8f2a '…' EX 20` : écrit la session et lui donne une durée de vie de 20 secondes, en une seule commande atomique (`EX` = expiration en secondes, `PX` = en millisecondes). Les apostrophes délimitent la valeur pour redis-cli, ce qui permet de garder les guillemets du JSON. Retour : `OK`.
- `TTL session:8f2a` : renvoie le temps de vie restant, en secondes. Retour : `(integer) 20`, ou un peu moins selon votre vitesse de frappe (par exemple `(integer) 17`).
- `GET session:8f2a` : lit la valeur tant que la clé n'a pas expiré. Retour : `"{\"user\": 42, \"panier\": [\"Clavier\"]}"` ; redis-cli fait précéder d'un `\` les guillemets internes à l'affichage. Redis ne connaît pas le JSON : la valeur est un bloc opaque. Pour lire seulement le panier, l'application doit récupérer toute la chaîne et la décoder elle-même.

Attendez 20 secondes, puis :

```redis
GET session:8f2a
TTL session:8f2a
```

**Ligne par ligne**

- `GET session:8f2a` : la clé a expiré, Redis ne renvoie plus rien. Retour : `(nil)`.
- `TTL session:8f2a` : retour : `(integer) -2`. `TTL` a trois types de réponse : un nombre positif (secondes restantes), `-1` (la clé existe mais n'expire pas), `-2` (la clé n'existe pas).

Résultat attendu : `(nil)` et `(integer) -2` (clé disparue). C'est le mécanisme des caches et des sessions web. Une clé expirée n'est jamais renvoyée : Redis la supprime lorsqu'on y accède, et un balayage périodique en tâche de fond élimine celles que personne ne lit plus. Attention : un nouveau `SET` sans option `EX` sur une clé qui a une expiration supprime cette expiration.

---

## Partie C – Hash et classement (5 min)

```redis
HSET client:42 nom Durand prenom Marie ville Lyon segment pro
HGET client:42 ville
HGETALL client:42
HINCRBY client:42 commandes 1

ZADD classement 120 client:42 300 client:7 45 client:13
ZINCRBY classement 200 client:42
ZRANGE classement 0 2 REV WITHSCORES
```

**Ligne par ligne – le hash `client:42`**

Un hash regroupe sous une seule clé plusieurs couples champ/valeur, à la manière d'une fiche. `client:42` (le hash) et `client:42:nom` (la chaîne de la partie A) sont deux clés différentes.

- `HSET client:42 nom Durand prenom Marie ville Lyon segment pro` : crée le hash `client:42` et y écrit quatre couples champ/valeur. Retour : `(integer) 4`, le nombre de champs **créés** (un champ existant mis à jour n'est pas compté).
- `HGET client:42 ville` : lit un seul champ, sans transférer toute la fiche. Retour : `"Lyon"`.
- `HGETALL client:42` : lit tous les champs avec leurs valeurs. Retour : une liste qui alterne champ et valeur :

  ```
  1) "nom"
  2) "Durand"
  3) "prenom"
  4) "Marie"
  5) "ville"
  6) "Lyon"
  7) "segment"
  8) "pro"
  ```

  Sur un petit hash, l'ordre d'insertion est conservé ; ce n'est pas garanti sur un grand hash.
- `HINCRBY client:42 commandes 1` : ajoute 1 au champ numérique `commandes`, de façon atomique comme `INCR`. Le champ n'existe pas : Redis le crée à 0, puis l'incrémente. Retour : `(integer) 1`. Le hash n'a pas de schéma : `client:42` a maintenant cinq champs, alors que les clients créés plus loin n'en auront que trois.

**Ligne par ligne – l'ensemble trié `classement`**

Un ensemble trié (`ZSET`) stocke des membres uniques associés à un score numérique. Redis le garde trié par score croissant à chaque écriture ; à score égal, les membres sont départagés par ordre lexicographique.

- `ZADD classement 120 client:42 300 client:7 45 client:13` : ajoute trois membres avec leurs scores initiaux (`client:13` à 45, `client:42` à 120, `client:7` à 300). Retour : `(integer) 3`, le nombre de membres créés (pour un membre déjà présent, `ZADD` met seulement son score à jour). Les membres sont de simples chaînes : Redis ne fait aucun lien entre le membre `client:42` et le hash `client:42`.
- `ZINCRBY classement 200 client:42` : ajoute 200 au score de `client:42` (120 + 200 = 320) et le repositionne aussitôt dans l'ordre. Retour : `"320"`.
- `ZRANGE classement 0 2 REV WITHSCORES` : lit les rangs 0 à 2 inclus (le top 3) par score décroissant (`REV`) et affiche les scores (`WITHSCORES`). Les rangs commencent à 0 et `-1` désigne le dernier élément. Retour : une liste qui alterne membre et score :

  ```
  1) "client:42"
  2) "320"
  3) "client:7"
  4) "300"
  5) "client:13"
  6) "45"
  ```

  > `ZREVRANGE classement 0 2 WITHSCORES` donne le même résultat, mais cette commande est dépréciée depuis Redis 6.2.

Résultat attendu : `client:42` passe en tête avec 320, devant `client:7` (300) et `client:13` (45). L'ensemble trié est maintenu trié à chaque écriture (`ZADD` et `ZINCRBY` en O(log N)) : le classement se lit sans calcul, en O(log N + M) où M est le nombre d'éléments lus.

*Pour aller plus loin* : `OBJECT ENCODING classement` renvoie `"listpack"`. Un petit ensemble trié (128 membres au plus, de 64 octets au plus, valeurs par défaut) est stocké dans une liste compacte ; au-delà, Redis passe à une *skip list* couplée à une table de hachage.

---

## Partie D – Chercher par contenu ? (6 min)

Ajoutez deux clients :

```redis
HSET client:7 nom Martin prenom Thomas ville Paris
HSET client:13 nom Simon prenom Jade ville Lyon
```

**Ligne par ligne**

- `HSET client:7 …` puis `HSET client:13 …` : créent deux nouveaux hash de trois champs chacun. Retour : `(integer) 3` pour chacun.

**Question** : comment obtenir « tous les clients de Lyon » ? Redis ne sait lire qu'à partir d'une clé. Il faut parcourir les clés puis lire chaque hash :

```redis
SCAN 0 MATCH client:* COUNT 100
```

**Ligne par ligne**

- `SCAN 0 MATCH client:* COUNT 100` : parcourt l'espace de clés par étapes, à partir du curseur `0`. `MATCH` filtre les **noms** de clés selon un motif (`*` remplace n'importe quelle suite de caractères) ; le contenu des hash n'est pas lu. `COUNT 100` indique la quantité de travail par appel : ce n'est pas une limite sur le nombre de résultats. Retour : le curseur suivant, puis les clés trouvées, dans un ordre quelconque :

  ```
  1) "0"
  2) 1) "client:42"
     2) "client:13"
     3) "client:7"
  ```

  Un curseur `"0"` signifie que le parcours est terminé. Sur une grosse base, il faut relancer `SCAN` avec le curseur renvoyé jusqu'à revenir à `0`. Contrairement à `KEYS`, `SCAN` ne bloque pas le serveur pendant le parcours.

Dans un terminal **bash** (hors `redis-cli`) :

```bash
for k in $(rcli --scan --pattern 'client:*'); do
  [ "$(rcli HGET "$k" ville)" = "Lyon" ] && echo "$k"
done
```

**Ligne par ligne**

- `for k in $(rcli --scan --pattern 'client:*'); do` : avec `--scan`, redis-cli enchaîne lui-même les appels `SCAN` jusqu'au curseur `0` et affiche une clé par ligne ; la boucle reçoit chaque clé tour à tour dans la variable `k`. Les apostrophes autour du motif empêchent bash d'interpréter le `*`.
- `[ "$(rcli HGET "$k" ville)" = "Lyon" ] && echo "$k"` : pour chaque clé, un nouvel appel à redis-cli lit le champ `ville` et le compare à `Lyon` ; si le test réussit, `&&` déclenche l'affichage de la clé. Quand sa sortie n'est pas un terminal, redis-cli affiche la valeur brute, sans guillemets : c'est ce qui permet la comparaison avec `Lyon`.
- `done` : fin de la boucle.

Retour : `client:42` et `client:13`, dans un ordre quelconque.

> Le motif `client:*` attraperait aussi une clé comme `client:42:nom` (supprimée en partie A) : un `HGET` sur une chaîne renverrait une erreur `WRONGTYPE`. Le choix des préfixes fait partie de la conception du modèle.

C'est un **parcours complet** : acceptable sur 3 clés, pas sur 10 millions (ici, un parcours de toutes les clés plus un aller-retour réseau par client). La solution clé-valeur : un **index maintenu par l'application**, mis à jour dans la même transaction que la donnée.

```redis
SADD ville:Lyon client:42 client:13
MULTI
HSET client:99 nom Petit prenom Paul ville Lyon
SADD ville:Lyon client:99
EXEC
SMEMBERS ville:Lyon
```

**Ligne par ligne**

- `SADD ville:Lyon client:42 client:13` : crée l'ensemble (*set*) `ville:Lyon` avec les identifiants des clients lyonnais déjà présents. C'est l'index secondaire, construit à la main : le nom de la clé porte la valeur recherchée, les membres pointent vers les clients. Retour : `(integer) 2`, le nombre de membres ajoutés (un set ignore les doublons).
- `MULTI` : ouvre une transaction. Les commandes suivantes sont mises en file d'attente au lieu d'être exécutées. Retour : `OK`, et l'invite devient `127.0.0.1:6379(TX)>`.
- `HSET client:99 nom Petit prenom Paul ville Lyon` : création du client, mise en file. Retour : `QUEUED`.
- `SADD ville:Lyon client:99` : mise à jour de l'index, mise en file dans la même transaction. Retour : `QUEUED`.
- `EXEC` : exécute les commandes en file, à la suite, sans qu'aucune commande d'un autre client ne s'intercale. Retour : un résultat par commande, dans l'ordre :

  ```
  1) (integer) 3
  2) (integer) 1
  ```

- `SMEMBERS ville:Lyon` : lit tous les membres de l'ensemble. Retour : `client:42`, `client:13`, `client:99`, dans un ordre quelconque (un set n'est pas ordonné).

Résultat attendu : `client:42`, `client:13`, `client:99`. Trouver les clients de Lyon ne demande plus qu'une lecture de l'index, quelle que soit la taille de la base ; le coût est reporté sur l'écriture, puisque chaque création ou modification de client doit aussi mettre l'index à jour.

> `MULTI`/`EXEC` garantit que les commandes s'exécutent ensemble, sans interruption. Ce n'est pas une transaction SQL : il n'y a pas de retour arrière. Si une commande échoue à l'exécution (par exemple sur une clé du mauvais type), les autres sont quand même appliquées. Seule une erreur détectée dès la mise en file (commande inconnue, mauvais nombre d'arguments) fait annuler toute la transaction par `EXEC`.

---

## Partie E – Bonus Redis 8 : le moteur de requêtes intégré (2 min)

Redis 8 intègre l'ancien module de recherche : il sait indexer le **contenu** des hash.

```redis
FT.CREATE idx:clients ON HASH PREFIX 1 client: SCHEMA ville TAG nom TEXT
FT.SEARCH idx:clients "@ville:{Lyon}" RETURN 2 nom ville
```

**Ligne par ligne**

- `FT.CREATE idx:clients ON HASH PREFIX 1 client: SCHEMA ville TAG nom TEXT` : crée l'index `idx:clients` sur les hash dont la clé commence par `client:` (`PREFIX 1` annonce un seul préfixe). `SCHEMA` déclare les champs indexés : `ville` en `TAG` (valeur exacte, adapté aux catégories) et `nom` en `TEXT` (texte intégral, découpé en mots). Les hash existants sont indexés en tâche de fond, puis chaque `HSET` ou `DEL` sur une clé `client:*` met l'index à jour automatiquement. Retour : `OK`.
- `FT.SEARCH idx:clients "@ville:{Lyon}" RETURN 2 nom ville` : cherche les clients dont le champ `ville` vaut `Lyon` (les accolades sont la syntaxe des champs `TAG`). `RETURN 2 nom ville` limite la réponse à deux champs (`2` est le nombre de champs listés). Retour : le nombre total de résultats, puis pour chaque client sa clé et les champs demandés (l'ordre des clients peut varier) :

  ```
  1) (integer) 3
  2) "client:42"
  3) 1) "nom"
     2) "Durand"
     3) "ville"
     4) "Lyon"
  4) "client:13"
  5) 1) "nom"
     2) "Simon"
     3) "ville"
     4) "Lyon"
  6) "client:99"
  7) 1) "nom"
     2) "Petit"
     3) "ville"
     4) "Lyon"
  ```

Ici, Redis maintient lui-même l'index secondaire que l'application gérait à la main en partie D.

Si la réponse commence par `ERR unknown command 'FT.CREATE'` (le message peut se poursuivre par `with args beginning with: …`), l'image utilisée ne charge pas le moteur de requêtes : passez cette partie.

Quittez avec `exit` : la session `redis-cli` se ferme et vous revenez au shell.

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
