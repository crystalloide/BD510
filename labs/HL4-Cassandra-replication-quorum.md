## BD510 – HL4 : Cassandra, réplication, hachage cohérent et quorum

> **Chapitre 2 – Caractéristiques NoSQL** (diapositives 41, 43 à 45, 47, 48 et 60 du support v1.1)
> Prérequis : profil `cassandra3`, conteneurs `bd510-cass1`, `bd510-cass2`, `bd510-cass3` *healthy* – Durée : **30 min**
> Blocs `cql` → session `cqlsh` ouverte avec `cql` (nœud 1) ; blocs `bash` → terminal Ubuntu.

## Objectifs

- Observer un anneau **sans maître** : 3 nœuds égaux, jetons, protocole **gossip**.
- Voir le **hachage cohérent** désigner les répliques de chaque clé.
- Régler la cohérence requête par requête (`ONE`, `QUORUM`, `ALL`) et vérifier **R + W > N**.
- Arrêter un nœud : quels niveaux de cohérence restent disponibles ?

---

## Partie A – L'anneau (5 min)

```bash
nt status
nt describecluster | head -12
nt gossipinfo | grep -E '^/|STATUS|DC|RACK' | head -12
```

Résultat attendu : trois lignes `UN` (*Up / Normal*), 16 jetons par nœud, un seul datacenter `dc1`, une seule version de schéma. `gossipinfo` montre l'état que chaque nœud diffuse aux autres.

Notez l'adresse IP de chaque nœud :

```bash
for n in 1 2 3; do echo "cass$n : $(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' bd510-cass$n)"; done
```

---

## Partie B – Keyspaces et répliques (6 min)

```bash
cql
```

```cql
CREATE KEYSPACE hl4 WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 3};
CREATE KEYSPACE hl4_rf1 WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 1};
CREATE TABLE hl4.soldes (compte text PRIMARY KEY, solde int);
CREATE TABLE hl4_rf1.soldes (compte text PRIMARY KEY, solde int);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('alice', 100);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('bob', 50);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('carole', 75);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('david', 20);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('emma', 90);
SELECT compte, token(compte) FROM hl4_rf1.soldes;
```

Le jeton (*token*) est le hachage Murmur3 de la clé de partition : c'est lui qui la place sur l'anneau. Dans un terminal **bash** :

```bash
nt status hl4 | grep UN
for k in alice bob carole david emma; do echo "$k -> $(nt getendpoints hl4_rf1 soldes $k)"; done
nt getendpoints hl4 soldes alice
```

Résultat attendu : avec `dc1: 3`, chaque nœud possède 100 % des données (`Owns (effective)`) et `alice` a 3 répliques ; avec `dc1: 1`, chaque compte est sur **un seul** nœud, réparti selon son jeton. **Repérez un compte hébergé sur `cass3`.**

---

## Partie C – Niveaux de cohérence (6 min)

Dans `cqlsh` :

```cql
CONSISTENCY QUORUM;
TRACING ON;
INSERT INTO hl4.soldes (compte, solde) VALUES ('alice', 100);
TRACING OFF;
CONSISTENCY ALL;
SELECT * FROM hl4.soldes WHERE compte = 'alice';
```

Résultat attendu : la trace montre le coordinateur (`cass1`) qui envoie la mutation aux **3 répliques** (`Sending MUTATION_REQ message to /172...`) et attend 2 accusés de réception en `QUORUM`. Le niveau est un **paramètre de chaque requête**, pas du cluster.

---

## Partie D – Panne d'un nœud (8 min)

Dans un terminal **bash** :

```bash
docker stop bd510-cass3
sleep 15; nt status | grep -E '^(UN|DN)'
```

Résultat attendu : `cass3` passe à `DN` (*Down*) après une dizaine de secondes, le temps que le **détecteur de pannes** du gossip le déclare absent.

Dans `cqlsh` (toujours connecté à `cass1`) :

```cql
CONSISTENCY ALL;
INSERT INTO hl4.soldes (compte, solde) VALUES ('bob', 50);
CONSISTENCY QUORUM;
INSERT INTO hl4.soldes (compte, solde) VALUES ('bob', 50);
SELECT * FROM hl4.soldes;
CONSISTENCY ONE;
SELECT * FROM hl4_rf1.soldes WHERE compte = 'xxx';
```

Remplacez `xxx` par le compte hébergé sur `cass3` (partie B). Résultat attendu :

```text
... Unavailable ... message="Cannot achieve consistency level ALL" info={'consistency': 'ALL', 'required_replicas': 3, 'alive_replicas': 2}
```

puis l'écriture et la lecture en `QUORUM` **réussissent** (2 répliques vivantes sur 3), et la lecture en `ONE` du compte hébergé sur `cass3` **échoue** : avec un facteur de réplication de 1, un nœud perdu rend ses données indisponibles.

Le coordinateur a gardé un **indice** (*hint*) pour `cass3` :

```bash
nt listpendinghints
```

---

## Partie E – Retour du nœud (3 min)

```bash
docker start bd510-cass3
sleep 40; nt status | grep -E '^(UN|DN)'
nt listpendinghints
```

Résultat attendu : `cass3` revient `UN`, puis la liste des indices se vide : l'écriture de `bob` manquée pendant la panne lui a été transmise (*hinted handoff*). La lecture avec réparation et l'anti-entropie (`nodetool repair`) complètent ce mécanisme : c'est la **cohérence à terme**.

---

## Partie F – Fin de journée, postes à 8 Go uniquement (2 min + attente)

Pour libérer la mémoire du jour 2, retirez proprement les nœuds 3 puis 2 de l'anneau : `decommission` transfère leurs données aux nœuds restants. L'option `--force` est nécessaire car les keyspaces système `system_distributed` (3 répliques) et `system_traces` (2 répliques) resteront sous-répliqués sur un anneau d'un seul nœud.

```bash
cql -e "DROP KEYSPACE hl4; DROP KEYSPACE hl4_rf1;"
nt 3 decommission --force && nt 2 decommission --force
nt status | grep -E '^(UN|DN)'
docker stop bd510-cass3 bd510-cass2
~/BD510/scripts/set-profiles.sh ""
```

Résultat attendu : un seul nœud `UN`. Sur un poste à 12 Go ou plus, **gardez les 3 nœuds** pour le jour 2.

## Questions

1. Avec N = 3, quelles combinaisons (R, W) garantissent de relire la dernière écriture validée ?
2. Pourquoi `ALL` est-il qualifié de « strict, fragile » sur la diapositive du quorum ?

## Solution

1. Toute combinaison où R + W > 3 : (QUORUM, QUORUM) = 2 + 2, (ONE, ALL) = 1 + 3, (ALL, ONE). La lecture croise alors au moins une réplique à jour.
2. `ALL` exige toutes les répliques : la perte d'un seul nœud rend l'opération impossible (partie D). `QUORUM` tolère la perte d'une réplique sur trois.

## Récapitulatif

- [x] Anneau sans maître, jetons, gossip et détection de panne
- [x] Hachage cohérent : `getendpoints` désigne les répliques de chaque clé
- [x] Cohérence réglable par requête ; R + W > N vérifié
- [x] Panne : `ALL` échoue, `QUORUM` passe ; *hinted handoff* au retour du nœud
