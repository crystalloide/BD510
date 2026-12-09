## BD510 – HL1 : transactions ACID et MVCC sous PostgreSQL 19

> **Chapitre 1 – Introduction** (diapositives 10 et 49 du support v1.1)
> Prérequis : HL00 terminé – Démarrage : `lab HL1` (PostgreSQL seul) – Durée : **20 min**
> Blocs `sql` → session `psql` ouverte avec la commande `pg`.

## Objectifs

- Vérifier l'**atomicité** : un virement réussit en entier ou pas du tout.
- Observer l'**isolation** et le **MVCC** : un lecteur n'est jamais bloqué, il lit la version précédente.
- Provoquer un **conflit d'écriture** en isolation `REPEATABLE READ`.

Cette référence relationnelle servira de point de comparaison pour la cohérence à terme des moteurs NoSQL (chapitre 2).

---

## Démarrage (1 min)

```bash
lab HL1
```

Résultat attendu : `bd510-postgres` *(healthy)*. Les moteurs d'un hand-lab précédent sont arrêtés ; leurs données restent dans les volumes Docker.

---

## Partie A – Deux sessions (2 min)

Ouvrez **deux terminaux** côte à côte, appelés **T1** et **T2**, et lancez dans **chacun** :


```bash
su - user     # mot de passe user
```
```bash
cd ~/BD510
```
```bash
source scripts/bd510-env.sh         # fonctions lab / pg / rcli / msh / cql / nt / cyp / es
```

Puis : 

```bash
pg
```

Dans les deux, l'invite `bd510=#` apparaît. Vérifiez le contenu de départ :

```sql
SELECT * FROM comptes ORDER BY id;
```

Résultat attendu : Alice 100.00, Bob 50.00. La table impose `solde >= 0` (contrainte `CHECK`).

---

## Partie B – Atomicité (5 min)

Dans **T1**, un virement de 30 € d'Alice vers Bob :

```sql
BEGIN;
UPDATE comptes SET solde = solde - 30 WHERE id = 1;
UPDATE comptes SET solde = solde + 30 WHERE id = 2;
COMMIT;
SELECT * FROM comptes ORDER BY id;
```

Résultat attendu : Alice 70.00, Bob 80.00.

Toujours dans **T1**, un virement de 200 € de Bob vers Alice, impossible :

```sql
BEGIN;
UPDATE comptes SET solde = solde + 200 WHERE id = 1;
UPDATE comptes SET solde = solde - 200 WHERE id = 2;
SELECT * FROM comptes;
ROLLBACK;
SELECT * FROM comptes ORDER BY id;
```

Résultat attendu :

```text
ERROR:  new row for relation "comptes" violates check constraint "comptes_solde_check"
ERROR:  current transaction is aborted, commands ignored until end of transaction block
```

puis, après `ROLLBACK`, Alice 70.00 et Bob 80.00 : le crédit de 200 € déjà exécuté a été annulé.

---

## Partie C – Isolation et MVCC (7 min)

Dans **T1**, ouvrez une transaction et modifiez Alice **sans valider** :

```sql
BEGIN;
SELECT pg_current_xact_id();
UPDATE comptes SET solde = solde - 10 WHERE id = 1;
SELECT xmin, xmax, * FROM comptes WHERE id = 1;
```

Notez le numéro de transaction (par exemple `736`) : la nouvelle version a `xmin = 736`, solde 60.00.

Dans **T2** :

```sql
SELECT xmin, xmax, * FROM comptes WHERE id = 1;
```

Résultat attendu : T2 n'est **pas bloquée** et lit l'**ancienne version** (solde 70.00) dont `xmax = 736` : cette version est en cours de remplacement par T1.

Toujours dans **T2**, tentez d'écrire la même ligne :

```sql
UPDATE comptes SET solde = solde + 5 WHERE id = 1;
```

T2 **attend** : deux écrivains sur la même ligne se sérialisent. Dans **T1** :

```sql
COMMIT;
```

T2 se débloque (`UPDATE 1`). Dans **T2** : `SELECT * FROM comptes WHERE id = 1;` donne 65.00 (60 + 5).

---

## Partie D – Conflit en REPEATABLE READ (4 min)

Dans **T1** :

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT solde FROM comptes WHERE id = 2;
```

Dans **T2** (validation automatique) :

```sql
UPDATE comptes SET solde = solde + 1 WHERE id = 2;
```

Dans **T1** :

```sql
SELECT solde FROM comptes WHERE id = 2;
UPDATE comptes SET solde = solde - 1 WHERE id = 2;
ROLLBACK;
```

Résultat attendu : T1 relit toujours **80.00** (son instantané), puis :

```text
ERROR:  could not serialize access due to concurrent update
```

L'application doit rejouer la transaction : c'est le **contrôle optimiste** de la diapositive MVCC.

---

## Partie E – Nettoyage des anciennes versions (2 min)

```sql
VACUUM (VERBOSE) comptes;
```

Résultat attendu (extrait) : `tuples: N removed, 2 remain` : les versions périmées créées par les mises à jour sont purgées en tâche de fond.

Quittez les deux sessions avec `\q`.

## Questions

1. Pourquoi T2 n'est-elle pas bloquée en lecture dans la partie C, alors qu'elle l'est en écriture ?
2. Que coûterait la même garantie ACID si les comptes d'Alice et de Bob étaient sur deux serveurs différents ?

## Solution

1. Le MVCC conserve plusieurs versions d'une ligne : un lecteur lit la dernière version validée visible dans son instantané, sans verrou. Deux écritures concurrentes sur la même ligne restent sérialisées par un verrou de ligne.
2. Il faudrait coordonner les deux serveurs (validation en deux phases ou consensus) : au moins un aller-retour réseau supplémentaire et un risque de blocage en cas de panne. C'est ce coût que beaucoup de moteurs NoSQL évitent en limitant les transactions à un enregistrement ou à une partition.

## Récapitulatif

- [x] Atomicité : `ROLLBACK` annule aussi les ordres déjà exécutés de la transaction
- [x] MVCC : lecteurs non bloqués, versions visibles par `xmin` / `xmax`
- [x] Conflit d'écriture détecté en `REPEATABLE READ`, purge par `VACUUM`
