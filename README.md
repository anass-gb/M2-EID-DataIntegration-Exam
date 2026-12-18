# M2 EID — Exercice 2 : Intégration de données hétérogènes (Oracle SQL / PL/SQL)

Statut : **phase 2** — import des 4 sources, diagnostic des anomalies, modèle cible créé (non alimenté).

- Analyse : [docs/ANALYSE.md](docs/ANALYSE.md)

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
./run_all.sh        # sortie complète dans results/run_all.log
```

| Script | Rôle | Statut |
|---|---|---|
| 01_sources.sql | Exécute le script original du professeur (3 tables) + contrôle 50/131/42 | fait |
| 02_import_txt.sql + import_pays_langues.ctl | Table `GROUPE_CSV_PAYS_LANGUES`, SQL*Loader UTF-8/CRLF, contrôle 51 | fait |
| 03_detection_anomalies.sql | Diagnostic A1–A14 (lecture seule) | fait |
| 04_destination.sql | DI_CONTINENT, DI_PAYS, DI_VILLE, DI_MAP_CORRECTION, DI_LOG_ANOMALIE | fait (vide) |
| 05_nettoyage.sql | Règles de standardisation | à faire |
| 06_integration_plsql.sql | Alimentation journalisée | à faire |
| 07_analyses.sql | Comptages, ROLLUP, CUBE | à faire |
| 08_validation.sql | Contrôles de cohérence | à faire |

## Choix techniques
- Sources jamais modifiées : 01 exécute le fichier original tel quel.
- `Country-English` (identifiant invalide) → `COUNTRY_ENGLISH` ; longueurs en `CHAR` pour l'arabe.
- `DI_NORM` = clé de comparaison (majuscules, sans accents, espaces → `-`) utilisée pour rapprocher, jamais pour écraser.
- `DI_PAYS.CODE_PAYS` et `ID_CONTINENT` nullables : aucun code ni continent inventé.
