# M2 EID — Exercice 2 : Intégration de données hétérogènes (Oracle SQL / PL/SQL)

Statut : **phase 1 (cadrage)**. Scripts SQL non implémentés.

- Analyse : [docs/ANALYSE.md](docs/ANALYSE.md)
- Sources : déposer les 3 fichiers du professeur dans `sources/` (non versionnés).
- Exécution prévue : `sqlplus user/pwd@db @run_all.sql` (base AL32UTF8).

| Script | Rôle |
|---|---|
| 01_sources.sql | Création/chargement des 3 tables sources fournies |
| 02_import_txt.sql | Import TXT (SQL*Loader) → GROUPE_CSV_PAYS_LANGUES |
| 03_detection_anomalies.sql | Requêtes de détection intra/inter-colonnes/inter-lignes |
| 04_destination.sql | Tables cibles + journal |
| 05_nettoyage.sql | Règles de standardisation |
| 06_integration_plsql.sql | Procédures d'intégration journalisées |
| 07_analyses.sql | Comptages, ROLLUP, CUBE |
| 08_validation.sql | Contrôles de cohérence |
