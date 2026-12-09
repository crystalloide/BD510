#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
BD510 - Conversion des CSV du dossier data/ vers les formats de chargement des moteurs.

  csv2json.py mongo   FICHIER.csv --id COLONNE           -> NDJSON pour mongoimport (types conserves)
  csv2json.py es-bulk FICHIER.csv --index NOM --id COL   -> NDJSON pour l'API _bulk d'Elasticsearch
  csv2json.py redis-clients   data/clients.csv           -> protocole RESP pour redis-cli --pipe
  csv2json.py redis-commandes data/commandes_hl7.csv     -> protocole RESP pour redis-cli --pipe

Les colonnes *_id et quantite deviennent des entiers ; prix_unitaire, montant et valeur
des decimaux ; date devient une date (MongoDB : $date ; Elasticsearch : chaine ISO).
Uniquement la bibliotheque standard Python 3.
"""
import argparse
import csv
import json
import sys

ENTIERS = {"client_id", "commande_id", "quantite"}
DECIMAUX = {"prix_unitaire", "montant", "valeur"}


def typer(row, mongo=False):
    doc = {}
    for k, v in row.items():
        if k in ENTIERS:
            doc[k] = int(v)
        elif k in DECIMAUX:
            doc[k] = float(v)
        elif k == "date" and mongo:
            doc[k] = {"$date": f"{v}T00:00:00Z"}
        else:
            doc[k] = v
    return doc


def resp(*args):
    """Une commande Redis au format RESP (tableau de chaines binaires)."""
    out = [f"*{len(args)}\r\n"]
    for a in args:
        b = str(a).encode("utf-8")
        out.append(f"${len(b)}\r\n")
        out.append(b.decode("utf-8") + "\r\n")
    return "".join(out)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("mode", choices=["mongo", "es-bulk", "redis-clients", "redis-commandes"])
    p.add_argument("fichier")
    p.add_argument("--id", help="colonne servant d'identifiant (_id)")
    p.add_argument("--index", help="index Elasticsearch cible")
    a = p.parse_args()

    with open(a.fichier, newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))

    w = sys.stdout
    if a.mode == "mongo":
        for r in rows:
            doc = typer(r, mongo=True)
            if a.id:
                doc = {"_id": doc[a.id], **doc}
            w.write(json.dumps(doc, ensure_ascii=False) + "\n")
    elif a.mode == "es-bulk":
        if not a.index:
            sys.exit("--index est obligatoire en mode es-bulk")
        for r in rows:
            doc = typer(r)
            action = {"index": {"_index": a.index}}
            if a.id:
                action["index"]["_id"] = str(doc[a.id])
            w.write(json.dumps(action) + "\n" + json.dumps(doc, ensure_ascii=False) + "\n")
    elif a.mode == "redis-clients":
        for r in rows:
            fields = [x for k in ("prenom", "nom", "ville", "email", "segment") for x in (k, r[k])]
            w.write(resp("HSET", f"client:{r['client_id']}", *fields))
    elif a.mode == "redis-commandes":
        for cid in sorted({r["client_id"] for r in rows}, key=int):
            w.write(resp("DEL", f"client:{cid}:commandes"))   # rechargement idempotent
        for r in rows:
            fields = [x for k in ("client_id", "date", "produit", "categorie", "quantite",
                                  "prix_unitaire", "montant", "statut") for x in (k, r[k])]
            w.write(resp("HSET", f"commande:{r['commande_id']}", *fields))
            w.write(resp("RPUSH", f"client:{r['client_id']}:commandes", r["commande_id"]))


if __name__ == "__main__":
    main()
