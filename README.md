# M2 EID — Exercice 2 : Intégration de données hétérogènes (Oracle SQL / PL/SQL)

**Implémentation terminée — validation Oracle en attente.**

Aucun script n'a encore été exécuté sous Oracle (conteneur Oracle non démarré faute d'espace disque). Résultats attendus calculés indépendamment par `scripts/reference_check.py` (Python, ne remplace pas un test Oracle).

- Analyse : [docs/ANALYSE.md](docs/ANALYSE.md)
- Documentation technique : [docs/DOCUMENTATION.md](docs/DOCUMENTATION.md)
- **Rapport final** : [docs/RAPPORT.md](docs/RAPPORT.md)

## Prérequis
1. Copier les 3 fichiers du professeur dans `sources/` (non versionnés, noms inchangés).
2. Créer `.env` (non versionné) :
   ```
   ORACLE_PASSWORD=<mot de passe SYS>
   APP_USER=DI_EXAM
   APP_USER_PASSWORD=<mot de passe utilisateur projet>
   ```
3. Démarrer Oracle 23ai Free (crée l'utilisateur projet dans `FREEPDB1`) :
   ```
   docker run -d --name di_oracle -p 1521:1521 --env-file .env -v "$PWD":/work:ro gvenzl/oracle-free
   docker logs -f di_oracle   # attendre "DATABASE IS READY TO USE!"
   ```

## Exécution
```
./run_all.sh                       # sortie complète dans results/run_all.log
python3 scripts/reference_check.py # résultats de référence indépendants
```

| Script | Rôle | Statut |
|---|---|---|
| 01_sources.sql | Exécute le script original du professeur (3 tables) + contrôle 50/131/42 | écrit, non exécuté |
| 02_import_txt.sql + import_pays_langues.ctl | Table `GROUPE_CSV_PAYS_LANGUES`, SQL*Loader UTF-8/CRLF, contrôle 51 | écrit, non exécuté |
| 03_detection_anomalies.sql | Diagnostic A1–A14 (lecture seule) | écrit, non exécuté |
| 04_destination.sql | DI_CONTINENT, DI_PAYS, DI_VILLE, DI_MAP_CORRECTION, DI_LOG_ANOMALIE | écrit, non exécuté |
| 05_nettoyage.sql | Fonctions DI_NORM/DI_CLEAN, 30 correspondances justifiées (26 corrections, 4 cas ambigus) | écrit, non exécuté |
| 06_integration_plsql.sql | Procédures PL/SQL + DI_P_MAIN (MERGE, journal) | écrit, non exécuté |
| 07_analyses.sql | 2.2.1 + ROLLUP + CUBE (GROUPING_ID) | écrit, non exécuté |
| 08_validation.sql | Contrôles OK/KO + reproductibilité | écrit, non exécuté |

## Choix techniques
- Sources jamais modifiées : 01 exécute le fichier original tel quel.
- `Country-English` (identifiant invalide) → `COUNTRY_ENGLISH` ; longueurs en `CHAR` pour l'arabe.
- `DI_NORM` = clé de comparaison (majuscules, sans accents, espaces → `-`) utilisée pour rapprocher, jamais pour écraser.
- `DI_PAYS.CODE_PAYS` et `ID_CONTINENT` nullables : aucun code ni continent inventé.
