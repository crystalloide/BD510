## BD510 – HL5 (optionnel) : replica set MongoDB, élection et w: "majority"

> **Chapitres 2 et 3** (diapositives 41 et 58 du support v1.1) – à réaliser en autonomie après la formation, avec le même environnement
> Démarrage : `lab HL5` (replica set de 3 membres, 1,5 Go) – Durée : **20 min**

## Objectifs

- Démarrer un **replica set** de 3 membres : un primaire, deux secondaires.
- Écrire avec l'accusé de réception `w: "majority"`.
- Arrêter le primaire et observer l'**élection** automatique d'un nouveau primaire.

---

## Partie A – Démarrer le replica set (5 min)

```bash
lab HL5
```

Résultat attendu : trois conteneurs `bd510-mongo-rs1` à `bd510-mongo-rs3` `Up`, et la ligne `replica set rs0 initialise` (ou `deja initialise` si le replica set a déjà servi). Le conteneur `bd510-mongo-rs-init` exécute cette initialisation puis s'arrête : c'est normal. Les autres moteurs sont arrêtés pendant ce lab ; leurs données sont conservées.

---

## Partie B – Observer et écrire (5 min)

```bash
docker exec -it bd510-mongo-rs1 mongosh --quiet
```

```js
rs.status().members.map(m => ({ membre: m.name, etat: m.stateStr, sante: m.health }))
```
```js
rs.conf().members.map(m => ({ membre: m.host, votes: m.votes, priorite: m.priority }))
```
```js
db.getSiblingDB("hl5").ventes.insertOne({ _id: 1, produit: "Clavier" }, { writeConcern: { w: "majority" } })
```

Résultat attendu : un `PRIMARY` et deux `SECONDARY`, 3 votants ; l'écriture est confirmée quand **2 membres sur 3** l'ont enregistrée. Notez le nom du primaire, puis quittez (`exit`).

```js
exit
```
---

## Partie C – Panne du primaire (8 min)

Remplacez `bd510-mongo-rs1` par le conteneur du primaire noté à la partie B :

```bash
docker stop bd510-mongo-rs1
sleep 15
docker exec -it bd510-mongo-rs2 mongosh --quiet --eval 'rs.status().members.map(m => m.name + " " + m.stateStr)'
```

Résultat attendu : l'ancien primaire est `(not reachable/healthy)`, un **nouveau primaire** a été élu parmi les deux membres restants (majorité 2 sur 3) en une dizaine de secondes.

Écrivez sur le nouveau primaire (remplacez `bd510-mongo-rs2` si besoin), puis redémarrez l'ancien :

```bash
docker exec -it bd510-mongo-rs2 mongosh --quiet --eval 'db.getSiblingDB("hl5").ventes.insertOne({ _id: 2, produit: "Souris" }, { writeConcern: { w: "majority" } })'
```
```bash
docker start bd510-mongo-rs1
sleep 15
docker exec -it bd510-mongo-rs1 mongosh --quiet --eval 'db.getMongo().setReadPref("secondaryPreferred"); print(rs.status().members.map(m => m.name + " " + m.stateStr)); print(db.getSiblingDB("hl5").ventes.countDocuments())'
```

Résultat attendu : l'ancien primaire revient comme **secondaire**, rattrape son retard en relisant l'oplog, et compte 2 documents.

---

## Partie D – Arrêt (1 min)

Le prochain `lab` arrête le replica set. Pour l'arrêter tout de suite :

```bash
lab stop
```

## Questions

1. Pourquoi un replica set compte-t-il un nombre **impair** de votants ?
2. Que devient une écriture en `w: 1` confirmée par le primaire juste avant sa panne, si aucun secondaire ne l'avait reçue ?

## Solution

1. L'élection exige une **majorité** des votants. Avec 3 votants, 2 suffisent : le replica set survit à la perte d'un membre. Avec 4 votants, il en faut 3 : on ne tolère toujours qu'une panne, pour un serveur de plus.
2. Elle est **annulée** (*rollback*) quand l'ancien primaire rejoint le replica set : le nouveau primaire ne l'a jamais reçue. `w: "majority"` garantit qu'une écriture confirmée survit à l'élection.
