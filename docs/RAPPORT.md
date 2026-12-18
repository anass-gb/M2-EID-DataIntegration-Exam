# Rapport final — Exercice 2 : Intégration de données hétérogènes

> **Statut d'exécution Oracle : en attente.** Les scripts 01–08 sont implémentés mais n'ont pas encore été
> exécutés sous Oracle (environnement limité par l'espace disque). Les chiffres ci-dessous proviennent de
> `scripts/reference_check.py` (réimplémentation indépendante des règles en Python à partir des fichiers sources).
> Ce sont des **résultats de référence**, pas des résultats d'exécution Oracle.

## 1. Sources

| Source | Lignes |
|---|---:|
| S1 GROUPE_VILLEPAYSCONTINENT | 50 |
| S2 GROUPE_VILLESPAYS | 131 |
| S3 GROUPE_PAYSCONTINENTS | 42 |
| S4 GROUPE_CSV_PAYS_LANGUES (TXT, SQL*Loader) | 51 |

## 2. Résultats de référence

| Indicateur | Valeur |
|---|---:|
| Lignes ville/pays S1+S2 | 181 |
| Lignes acceptées | 174 |
| Lignes rejetées | 7 |
| DI_PAYS | 59 (51 de S4 + 8 hors référentiels) |
| Pays sans code | 8 |
| Pays avec code alternatif S3 (GB1, GB2, USA) | 3 |
| DI_VILLE | 53 |
| Pays par continent | AFRIQUE 10, ASIE 8, EUROPE 7, inconnu 34 |

## 3. Justification des 7 lignes rejetées (toutes dans S2)

| # | Ville / Pays bruts | Motif | Justification |
|---|---|---|---|
| a | Dublin / ALEMANGNE | Inter-colonnes, ambigu | Dublin n'est pas une ville d'Allemagne ; aucune source ne donne le bon couple : ni le pays ni la ville ne peuvent être corrigés avec certitude |
| b | `   SOUSSE  ` / Italie | Incohérence ville/pays | SOUSSE est en TUNISIE dans S1 (référence ville→pays) ; 9 autres lignes S2 confirment TUNISIE |
| c | DJERBA / France | Incohérence ville/pays | DJERBA est en TUNISIE dans S1 ; 4 autres lignes S2 confirment |
| d | ALGER / ALGER | Pays ambigu | Nom de ville dans la colonne pays ; la ligne ALGER/ALGERIE existe déjà, aucune information perdue |
| e | TEHERAN / IRA | Pays ambigu | Troncature compatible avec IRAN **et** IRAQ (deux pays présents dans les sources) |
| f | TEHERAN / `       TYRAN` | Pays ambigu | Mot français existant (« tyran ») : le rapprochement avec IRAN n'est pas certain |
| g | `Paris          ` / Espagne | Incohérence ville/pays | PARIS est en FRANCE dans S1 et dans 10 lignes S2 (FRANCE, FRANC ou FR) |

Règle appliquée : une contradiction n'est jamais corrigée arbitrairement. La ligne est rejetée et journalisée
(`DI_LOG_ANOMALIE`, action `REJETE`), et aucune ville homonyme n'est créée sans preuve.
Les **doublons** (lignes identiques après nettoyage) ne sont pas comptés ici : ils sont acceptés, fusionnés,
journalisés `DOUBLON` et comptés dans `DI_VILLE.NB_OCCURRENCES`.

## 4. Justification des 34 pays sans continent

**Cause structurelle :** la table S3 s'appelle `GROUPE_PAYSCONTINENTS` mais ne contient **aucune colonne continent**
(ID, CountryFrenchName, CountryEnglishName). Le TXT (S4) n'en contient pas non plus.
La **seule** source de continent est S1, qui ne couvre que 25 pays. Tout pays du référentiel S3/S4 absent de S1
n'a donc aucun continent dans les données fournies. Conformément aux consignes, aucun continent n'est déduit
(`ID_CONTINENT` = NULL, action `SIGNALE` dans le journal).

Les 34 pays :
- **33 pays de S4 absents de S1** : Afrique-du-Sud, Angleterre, Arabie-saoudite, Argentine, Australie, Autriche,
  Brésil, Cameroun, Canada, Costa-Rica, Croatie, Danemark, Écosse, Équateur, États-Unis-d'Amérique, Géorgie,
  Hongrie, Irlande, Israël, Jordanie, Mexique, Nigeria, Norvège, Pays-Bas, Pays-de-Galles, Pologne,
  République-tchèque, Serbie, Slovénie, Suède, Suisse, Ukraine, Uruguay.
- **1 pays issu de S2** : IRAQ (ville BAGDAD) : S2 ne fournit pas de continent, et IRAQ est absent de S1, S3 et S4.

Les pays de S1 dont le nom était mal orthographié (ALLEMANGNE, CÔTE D'VOIRE) ont été rattachés à leur entrée du
référentiel via une correspondance explicite ; ils **ont** donc un continent et ne figurent pas dans cette liste.

## 5. Autres décisions signalées (non corrigées)
- RUSSIE classée ASIE dans S1 : pays transcontinental, valeur source conservée.
- ANGLETERRE (GB) et ROYAUME-UNI (UK) : recouvrement, deux entrées conservées comme dans S4.
- ANDERLECK : orthographe usuelle ANDERLECHT absente des sources, valeur conservée.
- Codes S3 ≠ S4 (GB1/SCT, GB2/WLS, USA/US) : code S4 retenu, code S3 conservé dans `CODE_ALT`.
- 8 pays absents des référentiels (SOUDAN, MALI, GABON, ETHIOPIE, IRAN, SYRIE, QATAR, IRAQ) : intégrés sans code,
  statut `A_VERIFIER`.

## 6. Villes par pays (référence)

| Continent | Pays | Villes |
|---|---|---:|
| AFRIQUE | ALGÉRIE | 1 |
| AFRIQUE | CÔTE-D'IVOIRE | 1 |
| AFRIQUE | ÉGYPTE | 2 |
| AFRIQUE | ETHIOPIE | 1 |
| AFRIQUE | GABON | 1 |
| AFRIQUE | MALI | 1 |
| AFRIQUE | MAROC | 4 |
| AFRIQUE | SÉNÉGAL | 1 |
| AFRIQUE | SOUDAN | 1 |
| AFRIQUE | TUNISIE | 9 |
| ASIE | CHINE | 2 |
| ASIE | CORÉE-DU-SUD | 1 |
| ASIE | INDE | 1 |
| ASIE | IRAN | 1 |
| ASIE | JAPON | 1 |
| ASIE | QATAR | 1 |
| ASIE | RUSSIE | 1 |
| ASIE | SYRIE | 1 |
| EUROPE | ALLEMAGNE | 2 |
| EUROPE | BELGIQUE | 2 |
| EUROPE | ESPAGNE | 3 |
| EUROPE | FRANCE | 6 |
| EUROPE | ITALIE | 2 |
| EUROPE | PORTUGAL | 2 |
| EUROPE | ROYAUME-UNI | 4 |
| (inconnu) | IRAQ | 1 |
| (inconnu) | 33 autres pays | 0 |
| **Total** | **59 pays** | **53** |

## 7. Validation prévue sous Oracle
`08_validation.sql` : 27 contrôles OK/KO (volumes, doublons, FK orphelines, contraintes, objets PL/SQL valides,
cohérence des agrégats ROLLUP/CUBE) + test de reproductibilité (empreinte des tables avant/après relance de `DI_P_MAIN`).
**Non exécuté à ce jour.**
