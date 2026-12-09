## BD510 – HL10 (optionnel) : arbre de décision, quatre cas d'usage

> **Chapitres 3 et 4** (diapositives 75, 76 et 88 du support v1.1) – exercice papier, à réaliser en autonomie ou en sous-groupes
> Durée : **20 min** (4 cas × 5 min)

## Objectif

Pour chaque cas : parcourir l'**arbre de décision** de la diapositive 88, choisir une **famille** et un **moteur**, proposer une **clé**, puis vérifier le choix avec les **critères** de la diapositive 75 (volumétrie, cohérence, disponibilité, latence, exploitation, licence, coût).

| Cas | Besoin |
|---|---|
| 1 – Sessions web | 2 millions d'utilisateurs connectés ; session lue à chaque clic (< 1 ms) ; perte acceptable d'une session en cas de panne ; expiration après 30 min d'inactivité |
| 2 – Catalogue produits | 80 000 produits aux caractéristiques très variables selon la catégorie ; recherche par critères ; mises à jour quotidiennes ; affichage d'une fiche complète en une lecture |
| 3 – Télémétrie de capteurs | 50 000 capteurs, une mesure toutes les 10 s, 3 sites en actif-actif ; lecture des courbes d'un capteur sur une période ; conservation 13 mois |
| 4 – Détection de fraude | cartes, marchands, appareils et adresses IP liés entre eux ; détecter en temps réel les cycles et les communautés suspectes à 3 ou 4 sauts |

Pour chaque cas, notez : le premier « oui » de l'arbre, la famille, le moteur, la clé, et le critère qui pourrait remettre le choix en cause.

## Solution

| Cas | Premier « oui » | Famille et moteur | Clé | Point de vigilance |
|---|---|---|---|---|
| 1 – Sessions | accès par clé, < 1 ms | clé-valeur : **Redis** ou **Valkey** | `session:<identifiant>` avec TTL de 1 800 s | toutes les sessions doivent tenir en mémoire ; réplication asynchrone acceptable car une session perdue se recrée |
| 2 – Catalogue | objets variés, requêtes riches | documents : **MongoDB** (Search intégré pour la recherche plein texte) | `_id` = référence produit ; index composés sur les critères de recherche | si la recherche textuelle et la pertinence dominent, ajouter **Elasticsearch** alimenté par CDC |
| 3 – Télémétrie | écritures massives, horodatées, multi-sites | colonnes : **Cassandra** (ou base de séries temporelles si un seul site) | `PRIMARY KEY ((capteur, jour), heure)` ; TTL de 13 mois ; compaction par fenêtres de temps | 5 000 écritures par seconde : dimensionner par un test de charge ; partitions bornées par le jour |
| 4 – Fraude | relations au cœur des requêtes | graphe : **Neo4j** | contraintes d'unicité sur les identifiants de carte, marchand, appareil | volumétrie : au-delà d'une machine, édition Infinigraph (sharding) ou découpage fonctionnel |

**À retenir** : l'arbre donne une **famille** ; les critères et un test de charge valident le **moteur**. Dans un système réel, les quatre cas cohabitent : c'est la **persistance polyglotte** (diapositive 77), à limiter au strict nécessaire.
