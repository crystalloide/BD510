### Redis : comment sont stockés physiquement `client:<id>`, `commande:<id>` et `client:<id>:commandes`

> Les trois structures sont en mémoire vive (RAM), et le chemin pour y arriver est le même pour les trois.
>
> Le disque ne sert qu'à les sauvegarder.

```text
Espace de clés (table de hachage)        Objets en mémoire
┌──────────────────────────┐
│ client:42             ───┼──────────►  Hash  · listpack : [nom][Durand][prenom][Marie][ville][Lyon]…
│ commande:66           ───┼──────────►  Hash  · listpack : [client_id][42][date][2026-03-14][montant][249.90]…
│ client:42:commandes   ───┼──────────►  Liste · listpack : [66][69][70][118][277]
└──────────────────────────┘
```

### 1. L'espace de clés : un grand dictionnaire

> Chaque base Redis est une table de hachage géante.
> 
> Chaque entrée associe un nom de clé à un petit objet qui indique le type (hash, liste…), l'encodage interne et l'adresse des données.
> 
> `client:42`, `commande:66` et `client:42:commandes` sont donc trois entrées totalement indépendantes :
>
>- les `:` ne sont qu'une convention de nommage : Redis n'a ni table, ni dossier, ni lien entre ces clés ;
>  
>- les durées de vie (TTL) sont rangées à part, dans une seconde table.

### 2. Les hash `client:<id>` et `commande:<id>` : un listpack

Un petit hash n'est pas stocké comme une vraie table de hachage. 

Redis utilise un **listpack**, c'est-à-dire un seul bloc de mémoire contigu :

- un en-tête de 6 octets (taille totale, nombre d'éléments) ;
- puis les champs et les valeurs à la suite (`nom`, `Durand`, `prenom`, `Marie`…), chaque élément portant sa propre longueur ;
- un octet de fin.

Les valeurs qui sont des nombres entiers, comme `42`, sont stockées en binaire sur 1 à 9 octets, pas sous forme de texte. 

Un `HGET client:42 ville` parcourt donc le bloc du début à la fin. 

C'est très rapide, parce que le bloc est petit et tient dans le cache du processeur.

Redis passe à une vraie table de hachage dès que le hash dépasse 512 champs, ou dès qu'une valeur dépasse 64 octets. 

Ce sont les réglages par défaut `hash-max-listpack-entries` et `hash-max-listpack-value`. 

**Mesure faite sur un Redis 7.0 :**

| Contenu du hash `client:42` | Encodage | Mémoire occupée |
|---|---|---|
| 4 champs courts | `listpack` | 120 octets |
| les mêmes + un champ de 70 octets | `hashtable` | 496 octets |

Cette conversion ne se fait que dans ce sens : un hash ne redevient pas listpack si on le vide ensuite.

### 3. La liste `client:<id>:commandes` : un listpack, puis une quicklist

Depuis Redis 7.2, une petite liste est elle aussi un simple listpack. 

Le lab tourne en Redis 8, donc `66`, `69`, `70`, `118` et `277` y sont stockés comme de petits entiers de quelques octets chacun.

Quand la liste grossit, Redis la transforme en **quicklist** : une liste chaînée de blocs, chaque bloc étant un listpack de 8 Ko au maximum (réglage `list-max-listpack-size -2`).

Ajouter un élément à une extrémité reste donc immédiat, quelle que soit la longueur de la liste. 

Sur Redis 7.0, `OBJECT ENCODING` affiche `quicklist` même pour une petite liste.

> Point important pour les stagiaires : la liste contient seulement la valeur `66`.
> 
> Le lien vers la clé `commande:66` n'existe que dans le code de l'application.

### 4. Sur disque

Le disque sert uniquement à la durabilité. Deux mécanismes existent, et ce qui est activé dépend de la configuration du conteneur du lab :

- **RDB** : un instantané binaire écrit régulièrement (`dump.rdb`), dans lequel les listpacks sont recopiés presque tels quels ;
- **AOF** : un journal des commandes d'écriture, rejoué au redémarrage.

### À vérifier dans le lab

```bash
rcli OBJECT ENCODING client:42             # listpack
rcli OBJECT ENCODING client:42:commandes   # listpack (Redis 7.2 et plus)
rcli MEMORY USAGE client:42                # nombre d'octets occupés
```
