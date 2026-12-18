"""Calcul de référence indépendant d'Oracle (Python stdlib).
Réimplémente les règles de 05/06 à partir des fichiers sources pour comparer avec les résultats Oracle.
Ce n'est PAS un test d'exécution Oracle/PL-SQL.
Usage : python3 scripts/reference_check.py
"""
import re
import sys
import unicodedata
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SQL = (ROOT / "sources/2026-12-18-DataIntegration_CTRL.sql").read_text(encoding="utf-8").replace("\r", "")
TXT = (ROOT / "sources/2026-12-18-Données_DI_TXT.txt").read_text(encoding="utf-8").replace("\r", "")
MAPSQL = (ROOT / "sql/05_nettoyage.sql").read_text(encoding="utf-8")


def norm(s):
    if s is None or not s.strip():
        return None
    s = s.strip().upper()
    s = "".join(c for c in unicodedata.normalize("NFD", s) if unicodedata.category(c) != "Mn")
    return re.sub(r"\s+", "-", s.replace("'", "-"))


def clean(s):
    return re.sub(r"\s+", "-", s.strip().upper()) if s and s.strip() else None


def values(table):
    out = []
    for v in re.findall(rf"(?im)^insert into {table} values\s*\((.*)\);", SQL):
        out.append([a.replace("''", "'") if a or not b else b for a, b in re.findall(r"'((?:[^']|'')*)'|(\d+)", v)])
    return out


s1 = [(f"{int(r[0]):03d}", r[1], r[2], r[3]) for r in values("GROUPE_VILLEPAYSCONTINENT")]
s2 = [(f"{i:03d}", r[0] or None, r[1] or None) for i, r in enumerate(values("GROUPE_VILLESPAYS"))]
s3 = values("GROUPE_PAYSCONTINENTS")
s4 = [l.split(";") for l in TXT.split("\n") if l]
assert (len(s1), len(s2), len(s3), len(s4)) == (50, 131, 42, 51), (len(s1), len(s2), len(s3), len(s4))

mapping = {}
for d, k, c, r in re.findall(r"SELECT '(VILLE|PAYS)'(?: d)?, ?'([^']+)'(?: k)?, ?(NULL|'[^']+')(?: c)?, ?'(\w+)'", MAPSQL):
    mapping[(d, k)] = (None if c == "NULL" else c.strip("'"), r)

pays = {}  # cle -> dict
for code, fr, en, ar in s4:
    pays[norm(fr)] = dict(code=code, alt=None, nom=fr.upper(), en=en, cont=set(), villes=set())
for code, fr, en in s3:
    k = norm(fr)
    if k in pays:
        if pays[k]["code"] != code:
            pays[k]["alt"] = code
    else:
        pays[k] = dict(code=code, alt=None, nom=fr.upper(), en=en, cont=set(), villes=set())


def resolve(p):
    k = norm(p)
    if k is None:
        return None, "VIDE"
    if ("PAYS", k) in mapping:
        c, r = mapping[("PAYS", k)]
        return c, r
    if k in pays:
        return k, "IDENTIQUE"
    for kk, v in pays.items():
        if norm(v["en"]) == k:
            return kk, "LANGUE_REF"
    if len(k) <= 3:
        for kk, v in pays.items():
            if k in (v["code"], v["alt"]):
                return kk, "ABREVIATION"
    return k, "INCONNU"


accepted, rejected = [], []
s1_ref = defaultdict(set)
for src, rows in (("S1", s1), ("S2", s2)):
    for row in rows:
        idl, v, p = row[0], row[1], row[2]
        cont = row[3] if src == "S1" else None
        m = mapping.get(("VILLE", norm(v)))
        if m and m[1] == "AMBIGU":
            rejected.append((src, idl, v, p, "VILLE_AMBIGU")); continue
        ville = m[0] if m else clean(v)
        k, r = resolve(p)
        if r == "VIDE":
            cands = {resolve(pp)[0] for vv, pp, _ in [(x[1], x[2], 0) for x in s1] if norm(vv) == norm(ville)}
            if len(cands) == 1:
                k = cands.pop()
            else:
                rejected.append((src, idl, v, p, "PAYS_VIDE")); continue
        elif r == "AMBIGU":
            rejected.append((src, idl, v, p, "PAYS_AMBIGU")); continue
        if src == "S2" and norm(ville) in s1_ref and k not in s1_ref[norm(ville)]:
            rejected.append((src, idl, v, p, "INCOHERENCE_VILLE_PAYS")); continue
        if src == "S1":
            s1_ref[norm(ville)].add(k)
        accepted.append((src, ville, k, cont))

for src, ville, k, cont in accepted:
    pays.setdefault(k, dict(code=None, alt=None, nom=k, en=None, cont=set(), villes=set()))
    pays[k]["villes"].add(norm(ville))
    if cont:
        pays[k]["cont"].add(cont)

out = []
P = out.append
P(f"Sources : S1={len(s1)} S2={len(s2)} S3={len(s3)} S4={len(s4)}")
P(f"Correspondances lues dans 05 : {len(mapping)}")
P(f"Lignes S1+S2 : acceptées={len(accepted)} rejetées={len(rejected)}")
for r in rejected:
    P(f"  REJET {r}")
P(f"DI_PAYS attendu : {len(pays)} (sans code : {sum(1 for v in pays.values() if not v['code'])}, "
  f"code alternatif S3 : {sum(1 for v in pays.values() if v['alt'])})")
P(f"DI_VILLE attendu : {sum(len(v['villes']) for v in pays.values())}")
multi = [k for k, v in pays.items() if len(v["cont"]) > 1]
P(f"Pays à continents multiples : {multi}")
cont = defaultdict(int)
for v in pays.values():
    cont[next(iter(v["cont"])) if len(v["cont"]) == 1 else "(CONTINENT INCONNU)"] += 1
P("Pays par continent : " + ", ".join(f"{c}={n}" for c, n in sorted(cont.items())))
P("Sans continent : " + ", ".join(sorted(v["nom"] for v in pays.values() if len(v["cont"]) != 1)))
P("Villes par pays (pays ayant au moins une ville) :")
for k, v in sorted(pays.items(), key=lambda kv: (next(iter(kv[1]["cont"])) if kv[1]["cont"] else "~", kv[0])):
    if v["villes"]:
        P(f"  {next(iter(v['cont'])) if v['cont'] else '(INCONNU)':10} {v['nom']:22} {len(v['villes']):2}  {sorted(v['villes'])}")
print("\n".join(out))
(ROOT / "results").mkdir(exist_ok=True)
(ROOT / "results/reference_python.txt").write_text("\n".join(out) + "\n", encoding="utf-8")
sys.exit(0)
