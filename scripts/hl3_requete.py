#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
BD510 - HL3 : la requete du mongosh executee depuis Python avec le pilote officiel pymongo.

Usage (apres source ~/BD510/scripts/bd510-env.sh) :
  ~/BD510/.venv/bin/python ~/BD510/scripts/hl3_requete.py [ville] [total_min]
"""
import json
import os
import re
import sys

from pymongo import MongoClient

password = os.environ.get("MONGO_PASSWORD")
if not password:   # echec explicite plutot qu'une connexion anonyme refusee plus loin
    sys.exit("MONGO_PASSWORD absent : lancez d'abord 'source ~/BD510/scripts/bd510-env.sh'")

ville = sys.argv[1] if len(sys.argv) > 1 else "Lille"
total_min = float(sys.argv[2]) if len(sys.argv) > 2 else 290

# authSource=admin : l'utilisateur bd510 est defini dans la base admin
uri = f"mongodb://bd510:{password}@localhost:27017/?authSource=admin"
filtre = {"client.ville": ville, "total": {"$gt": total_min}}

with MongoClient(uri, serverSelectionTimeoutMS=5000) as client:
    commandes = client["bd510"]["commandes"]
    print(f"Commandes de {ville} dont le total depasse {total_min} :",
          commandes.count_documents(filtre))
    for doc in commandes.find(filtre, {"_id": 1, "total": 1}).sort("total", -1).limit(3):
        print("  ", doc)
    plan = commandes.find(filtre).explain()["queryPlanner"]["winningPlan"]
    etapes = re.findall(r'"stage": "(\w+)"', json.dumps(plan))   # robuste au moteur classique ou SBE
    print("Etapes du plan retenu :", " <- ".join(etapes))
