## BD510 – HL4 : Cassandra, réplication, hachage cohérent et quorum

> **Chapitre 2 – Caractéristiques NoSQL** (diapositives 41, 43 à 45, 47, 48 et 60 du support v1.1)
> 
> Démarrage : `lab HL4` (anneau de 3 nœuds Cassandra, 3 à 5 min) – Durée : **30 min**
> 
> Blocs `cql` → session `cqlsh` ouverte avec `cql` (nœud 1) ; blocs `bash` → terminal Ubuntu.

## Objectifs

- Observer un anneau **sans maître** : 3 nœuds égaux, jetons, protocole **gossip**.
- Voir le **hachage cohérent** désigner les répliques de chaque clé.
- Régler la cohérence requête par requête (`ONE`, `QUORUM`, `ALL`) et vérifier **R + W > N**.
- Arrêter un nœud : quels niveaux de cohérence restent disponibles ?

---

## Démarrage (3 à 5 min, pendant la lecture des objectifs)

```bash
lab HL4
```

Les nœuds rejoignent l'anneau **l'un après l'autre** : `cass2` attend que `cass1` réponde, `cass3` attend `cass2`. Résultat attendu : `bd510-cass1`, `bd510-cass2` et `bd510-cass3` *(healthy)*. Les moteurs d'un hand-lab précédent sont arrêtés ; leurs données restent dans les volumes Docker.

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
CREATE KEYSPACE hl4_rf3 WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 3};
```
```cql
CREATE KEYSPACE hl4_rf1 WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 1};
```

```cql
CREATE TABLE hl4_rf1.soldes (compte text PRIMARY KEY, solde int);
```

```cql
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('alice', 100);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('bob', 50);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('carole', 75);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('david', 20);
INSERT INTO hl4_rf1.soldes (compte, solde) VALUES ('emma', 90);
```

```cql
SELECT compte, token(compte) FROM hl4_rf1.soldes;
```

```cql
CREATE TABLE hl4_rf3.soldes (compte text PRIMARY KEY, solde int);
```

```cql
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('alice', 100);
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('bob', 50);
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('carole', 75);
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('david', 20);
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('emma', 90);
```

```cql
SELECT compte, token(compte) FROM hl4_rf3.soldes;
```

```cql
exit
```

Le jeton (*token*) est le hachage Murmur3 de la clé de partition : c'est lui qui la place sur l'anneau. Dans un terminal **bash** :

```bash
nt status hl4_rf1
```
```bash
nt status hl4_rf1 | grep UN
```
```bash
for k in alice bob carole david emma; do echo "$k -> $(nt getendpoints hl4_rf1 soldes $k)"; done
```
```bash
nt getendpoints hl4_rf3 soldes alice
```

Résultat attendu : avec `dc1: 3`, chaque nœud possède 100 % des données (`Owns (effective)`) et `alice` a 3 répliques ; avec `dc1: 1`, chaque compte est sur **un seul** nœud, réparti selon son jeton. 

**Repérez au moins une partition hébergée sur `cass3`.** :

```bash
for k in alice bob carole david emma; do echo "$k -> $(nt getendpoints hl4_rf3 soldes $k)"; done
```

```cql
exit
```

---

## Partie C – Niveaux de cohérence (6 min)

Dans `cqlsh` :

```bash
cql
```

```cql
CONSISTENCY;
```

```cql
CONSISTENCY QUORUM;
```
```cql
TRACING ON;
```
```cql
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('alice', 100);
```
```cql
TRACING OFF;
```
```cql
CONSISTENCY ALL;
```
```cql
SELECT * FROM hl4_rf3.soldes WHERE compte = 'alice';
```

Résultat attendu : la trace montre le coordinateur (`cass1`) qui envoie la mutation aux **3 répliques** (`Sending MUTATION_REQ message to /172...`) et attend 2 accusés de réception en `QUORUM`. Le niveau est un **paramètre de chaque requête**, pas du cluster.

```cql
exit
```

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
cql
```

```cql
CONSISTENCY ALL;
```
```cql
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('bob', 50);
```

>Cela va échouer car il manque un noeud sur les 3 nécessaires pour respecter RF=3 
>
>( Rappel : cette table **soldes** est stockée avec les règles du keyspace **hl4_rf3** : c'est à dire 1 enregistrement est stocké sur 3 noeuds distincts dans le Datacenter DC1)
>
>Cela signifie que, dans notre exemple, dès qu'un noeud du Datacenter est absent, on n'atteint plus le niveau de cohérence exigé (ou **Consistency Level**) demandé (**CL=ALL**) : 
>
>soit 3 noeuds pour une table dans un Keyspace créé avec RF=3 

Revenons à une exigence moins forte : CL=2 ( = "QUORUM" dans notre cas puisque nous avons RF=3 défini pour le keyspace de la table) 

```cql
CONSISTENCY QUORUM;
```

```cql
INSERT INTO hl4_rf3.soldes (compte, solde) VALUES ('bob', 50);
```

```cql
SELECT * FROM hl4_rf3.soldes;
```

La mise à jour doit réussir : seuls 2 noeuds acquittent la mise à jour, mais c'est suffisant pour respecter le QUORUM exigé

```cql
exit;
```

On regarde maintenant ce qu'il se passe pour une table **soldes** créée dans un Keyspace **hl4_rf1** avec RF =1 : 1 enregistrement (partition) est stockée sur un seul des noeuds constituant le cluster Cassadra :

```bash
nt getendpoints hl4_rf1 soldes alice
```

> Pour info, cette commande est équivalente à **docker exec -it bd510-cass1 nodetool getendpoints hl4_rf3 soldes alice**

```bash
cql;
```

```cql
CONSISTENCY ONE;
```

```cql
SELECT * FROM hl4_rf1.soldes WHERE compte = 'alice';
```

Selon votre cas, remplacez `alice` par une partition hébergée sur `cass3` (partie B). 

Résultat attendu :

```text
... Unavailable ... message="Cannot achieve consistency level ALL" info={'consistency': 'ALL', 'required_replicas': 1, 'alive_replicas': 0}
```

Conclusion : la lecture en CL `ONE` de l'enregistrement hébergé sur `cass3` **échoue** : avec un facteur de réplication de 1, un nœud perdu rend ses données indisponibles.

```cql
exit
```

Revenons maintenant sur notre insertion tout à l'heure qui avait réussie malgré l'absence d'un noeud ( 2 replicas ont confirmé l'écriture sur les 3 normalement attendus pour RF=3) : 

L'écriture en `QUORUM` a réussi avec 2 accusés de réception sur 3. 

Le coordinateur `cass1` a gardé pour `cass3` un **indice** (*hint*) : la mutation de `bob`, à rejouer au retour du nœud. 

Les indices sont regroupés en mémoire, puis écrits toutes les 10 secondes dans un fichier par nœud destinataire. 

Dans un terminal **bash** :

```bash
sleep 10; docker exec bd510-cass1 ls -l /var/lib/cassandra/hints
nt status | grep DN
```

Résultat attendu : un fichier `<Host ID>-<horodatage>-<version>.hints`, dont le préfixe est le *Host ID* de `cass3`, avant-dernière colonne de sa ligne `DN`.

> **Pourquoi ne pas utiliser la commande `nt listpendinghints` ?** Cette commande ne liste que les fichiers d'indices **prêts à être envoyés**. Tant que `cass3` est absent, le fichier reste ouvert en écriture et la commande répond `This node does not have any pending hints`. Le fichier n'est fermé et mis en file d'envoi qu'au retour du nœud, puis envoyé dans les secondes qui suivent : la commande ne montre donc presque jamais rien dans ce scénario.
>

```bash
nt listpendinghints
```

> Pour info, cette commande est équivalente à **docker exec -it bd510-cass1 nodetool listpendinghints**

```bash
docker exec -it bd510-cass1 nodetool listpendinghints
```
---


---

## Partie E – Retour du nœud (3 min)


```bash
docker start bd510-cass3
until [ "$(nt status | grep -c '^UN')" -eq 3 ]; do sleep 5; done; nt status | grep -E '^(UN|DN)'
sleep 15; docker logs bd510-cass1 2>&1 | grep 'hinted handoff'
docker exec bd510-cass1 ls -l /var/lib/cassandra/hints
```

La boucle `until` attend que les trois nœuds soient `UN` (30 à 60 secondes). 

Résultat attendu :

```text
... Finished hinted handoff of file <Host ID de cass3>-<horodatage>-<version>.hints to endpoint /172.x.x.x:7000: <Host ID de cass3>
total 0
```

>Dès que `cass1` voit `cass3` revenu, il ferme le fichier d'indices, le rejoue vers `cass3` puis le supprime : l'écriture de `bob` manquée pendant la panne est transmise (*hinted handoff*). 
>
>Si la ligne `Finished hinted handoff` n'apparaît pas encore, relancez la commande `docker logs` 10 secondes plus tard. 
>
>Les indices ne sont gardés que 3 heures (`max_hint_window`) : au-delà, la lecture avec réparation et l'anti-entropie (`nodetool repair`) prennent le relais. 
>
>C'est la **cohérence à terme**.

---

## Partie F – Ramener l'anneau à un nœud (3 min)

Les hand-labs suivants (HL7a, HL8, HL9) utilisent `cass1` seul. Supprimez les keyspaces de HL4, puis retirez proprement les nœuds 3 et 2 de l'anneau :

```bash
cql -e "DROP KEYSPACE hl4_rf1; DROP KEYSPACE hl4_rf3;"
lab cassandra-solo
```

`lab cassandra-solo` lance `nodetool decommission --force` sur `cass3` puis sur `cass2` : chaque nœud transfère ses données aux nœuds restants, puis quitte l'anneau. L'option `--force` est nécessaire car les keyspaces système `system_distributed` (3 répliques) et `system_traces` (2 répliques) resteront sous-répliqués sur un anneau d'un seul nœud. Le script supprime ensuite les conteneurs et volumes de `cass2` et `cass3` : un nouveau `lab HL4` repartira de nœuds neufs.


```bash
nt status
```

Résultat attendu : une seule ligne `UN`, celle de `cass1`. Si vous oubliez cette partie, le premier `lab` suivant qui utilise `cass1` (HL7a, HL8, HL9) retire lui-même `cass2` et `cass3`.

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
