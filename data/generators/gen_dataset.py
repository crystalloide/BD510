#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
BD510 - Generateur du jeu de donnees des hand-labs (deterministe, graine 510).

Produit dans data/ :
  clients.csv          50 clients (client_id, prenom, nom, ville, email, segment)
  commandes.csv        10 000 commandes (une ligne = un produit commande) - HL9
  commandes_hl7.csv    les 300 premieres commandes - HL7a / HL7b
  mesures.csv          10 000 mesures de capteurs (5 capteurs x 2 jours x 1 000) - HL8
  alertes.csv          mesures superieures a 30 degres, pour la table alertes_par_jour - HL8
  expected-results.txt resultats attendus (corrige des hand-labs)

Usage : python3 data/generators/gen_dataset.py
Uniquement la bibliotheque standard Python 3.
"""
import csv
import math
import random
from collections import Counter
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

SEED = 510
DATA = Path(__file__).resolve().parents[1]

PRENOMS = ["Marie", "Thomas", "Camille", "Lucas", "Léa", "Hugo", "Chloé", "Louis", "Manon", "Jules",
           "Inès", "Arthur", "Sarah", "Nathan", "Emma", "Paul", "Jade", "Adam", "Lina", "Victor"]
NOMS = ["Durand", "Martin", "Bernard", "Petit", "Robert", "Richard", "Moreau", "Simon", "Laurent", "Lefèvre",
        "Michel", "Garcia", "David", "Bertrand", "Roux", "Vincent", "Fournier", "Morel", "Girard", "André"]
VILLES = ["Lyon", "Paris", "Lille", "Nantes", "Bordeaux", "Toulouse", "Rennes", "Nice"]
POIDS_VILLES = [4, 5, 2, 2, 2, 2, 1, 1]
PRODUITS = [  # (produit, categorie, prix unitaire)
    ("Clavier", "Informatique", 49.90), ("Souris", "Informatique", 19.90), ("Écran 27 pouces", "Informatique", 249.00),
    ("Casque audio", "Audio", 89.00), ("Enceinte Bluetooth", "Audio", 59.90), ("Webcam", "Informatique", 69.00),
    ("Disque SSD 1 To", "Stockage", 89.90), ("Clé USB 128 Go", "Stockage", 15.90), ("Câble USB-C", "Accessoires", 9.90),
    ("Station d'accueil", "Accessoires", 129.00), ("Tapis de souris", "Accessoires", 12.50), ("Micro USB", "Audio", 79.00),
    ("Ordinateur portable", "Informatique", 899.00), ("Tablette", "Informatique", 399.00), ("Imprimante", "Bureautique", 149.00),
    ("Ramette papier", "Bureautique", 6.90), ("Lampe de bureau", "Bureautique", 34.90), ("Chaise de bureau", "Mobilier", 189.00),
    ("Bureau assis-debout", "Mobilier", 449.00), ("Multiprise", "Accessoires", 19.90),
]
STATUTS = ["validée", "livrée", "annulée"]
POIDS_STATUTS = [60, 33, 7]


def ascii_mail(text):
    table = str.maketrans("éèêëàâîïôöùûüç", "eeeeaaiioouuuc")
    return text.lower().translate(table).replace(" ", "").replace("'", "")


def gen_clients(rnd):
    clients = []
    for cid in range(1, 51):
        prenom, nom = rnd.choice(PRENOMS), rnd.choice(NOMS)
        ville = rnd.choices(VILLES, POIDS_VILLES)[0]
        segment = "pro" if rnd.random() < 0.3 else "particulier"
        clients.append({"client_id": cid, "prenom": prenom, "nom": nom, "ville": ville, "segment": segment})
    # clients repris dans le support (diapositives 9, 68, 69)
    clients[41].update(prenom="Marie", nom="Durand", ville="Lyon", segment="pro")       # client 42
    clients[6].update(prenom="Thomas", nom="Martin", ville="Paris", segment="particulier")  # client 7
    for c in clients:
        c["email"] = f"{ascii_mail(c['prenom'])}.{ascii_mail(c['nom'])}{c['client_id']}@exemple.fr"
    return clients


def gen_commandes(rnd, n=10_000):
    debut = date(2026, 1, 1)
    commandes = []
    for oid in range(1, n + 1):
        produit, categorie, prix = rnd.choice(PRODUITS)
        qte = rnd.choices([1, 2, 3, 4, 5], [55, 25, 10, 6, 4])[0]
        jour = debut + timedelta(days=rnd.randrange(0, 334))   # jusqu'au 30/11/2026
        commandes.append({
            "commande_id": oid, "client_id": rnd.randint(1, 50), "date": jour.isoformat(),
            "produit": produit, "categorie": categorie, "quantite": qte,
            "prix_unitaire": f"{prix:.2f}", "montant": f"{prix * qte:.2f}",
            "statut": rnd.choices(STATUTS, POIDS_STATUTS)[0],
        })
    return commandes


def gen_mesures(rnd):
    mesures = []
    for jour in (date(2026, 12, 7), date(2026, 12, 8)):
        for k in range(1, 6):
            capteur = f"capteur-{k:02d}"
            base = 19.0 + k
            for i in range(1000):
                sec = 86 * i
                ts = datetime(jour.year, jour.month, jour.day, tzinfo=timezone.utc) + timedelta(seconds=sec)
                v = base + 4 * math.sin(2 * math.pi * (sec - 6 * 3600) / 86400) + rnd.uniform(-1.0, 1.0)
                # surchauffe simulee : capteur-03 le 7 decembre entre 14h00 et 14h30
                if capteur == "capteur-03" and jour.day == 7 and 14 * 3600 <= sec < 14 * 3600 + 1800:
                    v = 31.0 + rnd.uniform(0, 2.5)
                mesures.append({"capteur": capteur, "jour": jour.isoformat(),
                                "heure": ts.strftime("%Y-%m-%d %H:%M:%S+0000"), "valeur": f"{v:.2f}"})
    return mesures


def write_csv(path, rows, fields):
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fields, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)


def main():
    rnd = random.Random(SEED)
    clients = gen_clients(rnd)
    commandes = gen_commandes(rnd)
    mesures = gen_mesures(rnd)
    alertes = [m for m in mesures if float(m["valeur"]) > 30]

    write_csv(DATA / "clients.csv", clients, ["client_id", "prenom", "nom", "ville", "email", "segment"])
    cfields = ["commande_id", "client_id", "date", "produit", "categorie", "quantite", "prix_unitaire", "montant", "statut"]
    write_csv(DATA / "commandes.csv", commandes, cfields)
    write_csv(DATA / "commandes_hl7.csv", commandes[:300], cfields)
    write_csv(DATA / "mesures.csv", mesures, ["capteur", "jour", "heure", "valeur"])
    write_csv(DATA / "alertes.csv", alertes, ["jour", "heure", "capteur", "valeur"])

    # ------------------------------------------------------------------ corrige
    hl7 = commandes[:300]
    lyon = sorted(c["client_id"] for c in clients if c["ville"] == "Lyon")
    cmd42 = [c for c in hl7 if c["client_id"] == 42]
    hl3_lille = sum(1 for i in range(1, 50001) if i % 8 == 2 and (i % 300) + 0.5 > 290)
    plage = [m for m in mesures if m["capteur"] == "capteur-03" and m["jour"] == "2026-12-07"
             and "2026-12-07 10:00:00" <= m["heure"][:19] < "2026-12-07 11:00:00"]
    lignes = [
        "BD510 - resultats attendus (generes par data/generators/gen_dataset.py, graine 510)",
        f"clients.csv           : {len(clients)} clients ; villes : {dict(Counter(c['ville'] for c in clients))}",
        f"clients de Lyon       : {len(lyon)} -> {lyon}",
        f"client 42             : {clients[41]['prenom']} {clients[41]['nom']}, {clients[41]['ville']}",
        f"commandes.csv         : {len(commandes)} commandes ; statuts : {dict(Counter(c['statut'] for c in commandes))}",
        f"commandes_hl7.csv     : {len(hl7)} commandes ; commandes du client 42 : {len(cmd42)} -> {[c['commande_id'] for c in cmd42]}",
        f"HL3 Lille, total > 290 (50 000 documents generes dans mongosh) : {hl3_lille}",
        f"mesures.csv           : {len(mesures)} mesures",
        f"HL8 capteur-03, 7/12, 10h-11h : {len(plage)} mesures",
        f"HL8 valeur > 30       : {len(alertes)} mesures (alertes.csv) ; par jour : {dict(Counter(a['jour'] for a in alertes))}",
    ]
    (DATA / "expected-results.txt").write_text("\n".join(lignes) + "\n", encoding="utf-8")
    print("\n".join(lignes))


if __name__ == "__main__":
    main()
