## Si la commande **lab** n'est pas trouvée dans le terminal ouvert : 

```bash
cd ~/
```

```bash
rm -Rf ~/BD510
```

```bash
git clone https://github.com/crystalloide/BD510.git ~/BD510
```

```bash
cd ~/BD510
source scripts/bd510-env.sh         # fonctions lab / pg / rcli / msh / cql / nt / cyp / es
```

```bash
lab telecharge                      # images des moteurs + construction de l'image HBase (~6,5 Go, une fois)
```
