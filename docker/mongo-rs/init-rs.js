// BD510 - initialisation du replica set rs0 (profil rs) : idempotent
const membres = ["mongo-rs1:27017", "mongo-rs2:27017", "mongo-rs3:27017"];
for (const h of membres) {            // attendre que les 3 membres repondent
  for (let essai = 0; ; essai++) {
    try { new Mongo(h).getDB("admin").runCommand({ ping: 1 }); break; }
    catch (e) { if (essai > 60) throw e; sleep(1000); }
  }
}
try {
  rs.status();
  print("replica set rs0 deja initialise");
} catch (e) {
  rs.initiate({ _id: "rs0", members: membres.map((h, i) => ({ _id: i, host: h })) });
  print("replica set rs0 initialise");
}
