## BD510 – HL8 : modéliser par la requête, la clé composite Cassandra

> **Chapitre 4 – Mise en œuvre** (diapositives 81, 84 à 87 et 89 du support v1.1)
> Prérequis : keyspace `bd510` créé en HL7a – Démarrage : `lab HL8` (Cassandra sur `cass1`) – Durée : **25 min**
> Jeu de données : `data/mesures.csv`, 10 000 mesures (5 capteurs, 2 jours, une mesure toutes les 86 s).

## Objectifs

- Créer une table dont la **clé composite** décrit la requête : partition `(capteur, jour)`, tri par `heure`.
- Comparer une requête **sur une partition** et une requête **sans clé de partition**.
- Appliquer la règle « **une requête, une table** ».

---

## Démarrage (1 min)

```bash
lab HL8
```

Résultat attendu : `bd510-cass1` *(healthy)*. Les moteurs d'un hand-lab précédent sont arrêtés ; leurs données restent dans les volumes Docker.

---

## Partie A – Table et chargement (6 min)

```bash
cql
```

```cql
CREATE TABLE IF NOT EXISTS bd510.mesures (
  capteur text, jour date, heure timestamp, valeur double,
  PRIMARY KEY ((capteur, jour), heure)
) WITH CLUSTERING ORDER BY (heure ASC);

COPY bd510.mesures (capteur, jour, heure, valeur) FROM '/data/import/mesures.csv'
  WITH HEADER = true AND DATETIMEFORMAT = '%Y-%m-%d %H:%M:%S%z';
```

Résultat attendu : `10000 rows imported from 1 files`.

- `(capteur, jour)` : **clé de partition**, hachée, elle choisit le nœud. Toutes les mesures d'un capteur pour un jour sont rangées ensemble.
- `heure` : **colonne de regroupement**, elle trie les lignes dans la partition.
- Le découpage par jour (*bucketing*) borne la taille des partitions : 1 000 lignes au plus par partition ici.

---

## Partie B – Requête efficace : une partition, une plage (5 min)

```cql
TRACING ON;
SELECT heure, valeur FROM bd510.mesures
 WHERE capteur = 'capteur-03' AND jour = '2026-12-07'
   AND heure >= '2026-12-07 10:00:00+0000' AND heure < '2026-12-07 11:00:00+0000';
TRACING OFF;
```

Résultat attendu : **42 lignes**, triées par heure ; la trace mentionne une lecture sur **une seule partition** (`Executing single-partition query on mesures`).

---

## Partie C – Requête à proscrire (6 min)

« Quelles mesures dépassent 30 degrés ? »

```cql
SELECT capteur, heure, valeur FROM bd510.mesures WHERE valeur > 30;
```

Résultat attendu : requête **refusée** (`Cannot execute this query as it might involve data filtering ... use ALLOW FILTERING`). Forcez-la pour mesurer son coût :

```cql
TRACING ON;
SELECT capteur, heure, valeur FROM bd510.mesures WHERE valeur > 30 ALLOW FILTERING;
TRACING OFF;
```

Résultat attendu : **20 lignes**, mais la trace montre des requêtes **sur des plages de jetons** (`Submitting range requests ...`) : toutes les partitions de tous les nœuds sont lues pour en garder 0,2 %. Sur un an de mesures, cette requête lirait tout le cluster.

---

## Partie D – Une requête, une table (6 min)

On crée la table qui **répond** à la question « alertes d'un jour, des plus fortes aux plus faibles » :

```cql
CREATE TABLE IF NOT EXISTS bd510.alertes_par_jour (
  jour date, valeur double, heure timestamp, capteur text,
  PRIMARY KEY ((jour), valeur, heure, capteur)
) WITH CLUSTERING ORDER BY (valeur DESC, heure ASC, capteur ASC);

COPY bd510.alertes_par_jour (jour, heure, capteur, valeur) FROM '/data/import/alertes.csv'
  WITH HEADER = true AND DATETIMEFORMAT = '%Y-%m-%d %H:%M:%S%z';

SELECT valeur, heure, capteur FROM bd510.alertes_par_jour
 WHERE jour = '2026-12-07' AND valeur > 30 LIMIT 5;
```

Résultat attendu : les 5 plus fortes valeurs du 7 décembre, lues dans **une seule partition**, déjà triées. Dans une application, chaque mesure supérieure au seuil est écrite **dans les deux tables** (double écriture, au besoin en `BEGIN BATCH ... APPLY BATCH`).


Quittez `cqlsh` avec `exit` :

```cql
exit
```

Taille des partitions (dans un terminal **bash**) :

```bash
nt flush bd510
```
```bash
nt tablestats bd510.mesures | grep -E 'Number of partitions|Compacted partition (maximum|mean) bytes'
```

## Questions

1. Que se passerait-il avec `PRIMARY KEY ((capteur), heure)`, sans le jour, après trois ans de mesures toutes les 86 secondes ?
2. Pourquoi `valeur` est-elle la première colonne de regroupement de `alertes_par_jour` ?

## Solution

1. Une partition par capteur, qui grossit sans fin : 1 000 lignes par jour, soit plus d'un million en trois ans. Les partitions géantes dégradent lectures, compactions et réparations ; on vise au plus 100 Mo par partition. Le jour dans la clé de partition borne cette croissance.
2. Une restriction par intervalle (`valeur > 30`) n'est permise que sur une colonne de regroupement, dans l'ordre de la clé ; placée en premier et triée en `DESC`, `valeur` permet de lire directement les plus fortes alertes. `heure` et `capteur` complètent la clé pour qu'elle reste unique.

## Récapitulatif

- [x] Clé composite : partition `(capteur, jour)`, regroupement `heure`
- [x] Lecture d'une plage dans une partition : rapide et triée
- [x] `ALLOW FILTERING` : parcours de tout le cluster, signe d'un modèle inadapté
- [x] Une table par requête, alimentée par double écriture
