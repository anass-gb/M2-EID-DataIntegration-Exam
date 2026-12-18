# Documentation technique — Exercice 2

> **Implémentation terminée — validation Oracle en attente.** Aucun script n'a encore été exécuté sous Oracle.
> Les chiffres ci-dessous marqués *(réf. Python)* proviennent de `scripts/reference_check.py`, une réimplémentation
> indépendante des règles. Ils servent de résultats attendus, pas de preuve d'exécution Oracle.

## 1. Modèle relationnel final

```
DI_CONTINENT (ID_CONTINENT PK, NOM UNIQUE)
      1 ──── 0..n
DI_PAYS (ID_PAYS PK, CODE_PAYS UNIQUE NULL, CODE_ALT, NOM_FR, NOM_FR_CLE UNIQUE,
         NOM_EN, NOM_AR, ID_CONTINENT FK NULL, SOURCES, STATUT ∈ {VALIDE, A_VERIFIER})
      1 ──── 0..n
DI_VILLE (ID_VILLE PK, NOM, ID_PAYS FK NOT NULL, SOURCES, NB_OCCURRENCES, UNIQUE(NOM, ID_PAYS))

DI_MAP_CORRECTION (DOMAINE, VALEUR_CLE) UNIQUE → VALEUR_CORRIGEE, REGLE, JUSTIFICATION
DI_LOG_ANOMALIE   (SOURCE, ID_LIGNE, COLONNE, TYPE_ANOMALIE, CATEGORIE, VALEUR_BRUTE, VALEUR_CORRIGEE, ACTION, REGLE)
DI_STG_VILLE      table de travail : 1 ligne par occurrence S1/S2 + décision ACCEPTE/REJETE
```
- `CODE_PAYS` nullable : un pays absent de S3/S4 (ex. SOUDAN) ne reçoit pas de code inventé.
- `ID_CONTINENT` nullable : un continent absent reste NULL et est signalé.
- `UNIQUE(NOM, ID_PAYS)` : deux villes homonymes de pays différents restent distinctes.
- CHECK : noms en majuscules sans espaces aux bords, valeurs autorisées de `ACTION`, `TYPE_ANOMALIE`, `REGLE`, cohérence `AMBIGU` ⇔ pas de correction.

## 2. Processus d'intégration

| Étape | Script | Contenu |
|---|---|---|
| 1 | 01 | Exécution du script original du professeur (S1, S2, S3), contrôle 50/131/42 |
| 2 | 02 | Table S4 + SQL*Loader (`CHARACTERSET UTF8`, `STR X'0D0A'`), contrôle 51 |
| 3 | 03 | Diagnostic A1–A14 en lecture seule |
| 4 | 04 | Création du modèle cible |
| 5 | 05 | Fonctions de standardisation + 30 correspondances justifiées (26 corrections, 4 cas ambigus) |
| 6 | 06 | Procédures PL/SQL, `DI_P_MAIN` exécutée deux fois (idempotence) |
| 7 | 07 | Analyses 2.2.1 et 2.2.2 |
| 8 | 08 | Contrôles OK/KO + test de reproductibilité |

Priorité des sources : **S4** (51 pays, FR/EN/AR) = référentiel maître ; **S3** = réconciliation des codes ;
**S1** = seule source de continents et référence ville→pays ; **S2** = occurrences à contrôler contre S1.

## 3. Typologie des anomalies (journal `DI_LOG_ANOMALIE`)

| Type | Catégories | Décision |
|---|---|---|
| INTRA | ESPACES, CASSE, SEPARATEUR | CORRIGE |
| INTRA | ORTHOGRAPHE, LANGUE, VARIANTE, LANGUE_REF, ABREVIATION | CORRIGE (règle explicite) |
| INTRA | AMBIGU (IRA, TYRAN, ALGER en colonne pays) | REJETE |
| INTRA | ORTHOGRAPHE_PROBABLE (ANDERLECK) | SIGNALE |
| INTRA / INTER_LIG | VALEUR_MANQUANTE | CORRIGE si pays unique dans S1, sinon REJETE |
| INTER_COL | INCOHERENCE_VILLE_PAYS (SOUSSE/Italie, DJERBA/France, Paris/Espagne), AMBIGU (Dublin/Alemangne) | REJETE |
| INTER_COL | CONTINENT_DISCUTABLE (Russie/Asie) | SIGNALE |
| INTER_LIG | DOUBLON | REJETE (fusionné, compté dans `NB_OCCURRENCES`) |
| INTER_LIG | CODE_PAYS_DIFFERENT (GB1/SCT, GB2/WLS, USA/US) | CORRIGE (code S4 retenu, code S3 dans `CODE_ALT`) |
| INTER_LIG | PAYS_ABSENT_S3, PAYS_HORS_REFERENTIEL, PAYS_SANS_CONTINENT, RECOUVREMENT_PAYS (GB/UK) | SIGNALE |

## 4. Règles de nettoyage

1. **Format** (`DI_CLEAN`) : TRIM, MAJUSCULES, espaces internes → `-` (convention de S1 : `NEW-DELHI`, `ORLY-VILLE`). Accents conservés pour l'affichage.
2. **Clé de comparaison** (`DI_NORM`) : `DI_CLEAN` + suppression des accents + apostrophe → `-`. Utilisée pour rapprocher, jamais stockée à la place de la valeur.
3. **Correspondances explicites** (`DI_MAP_CORRECTION`) : chaque correction est listée avec sa justification ; la forme corrigée doit exister dans une source.
   Une correction plausible dont la forme correcte est absente des sources (ANDERLECK→ANDERLECHT) n'est **pas** appliquée.
4. **Référentiel** : nom anglais S3/S4 (SPAIN, ALGERIA, EGYPT) et code pays (FR) résolus automatiquement.
5. **Valeur manquante** : pays complété uniquement si la ville a **un seul** pays dans S1.
6. **Conflit ville/pays** : une ligne S2 qui contredit S1 est rejetée (ni corrigée, ni créée comme homonyme).
7. **Continent** : uniquement depuis S1 ; jamais déduit.

## 5. Procédures PL/SQL (06)

| Objet | Rôle |
|---|---|
| `DI_LOG` | Insertion d'une ligne de journal |
| `DI_MAPPER` (05) | Recherche d'une correspondance explicite |
| `DI_RESOUDRE_PAYS` | Nom brut → clé pays : correspondance > nom FR > nom EN > code > INCONNU (référentiel S3/S4 uniquement, `STATUT = 'VALIDE'`) |
| `DI_P_REFERENTIEL_PAYS` | `MERGE` de S4, puis fusion de S3 (codes divergents → `CODE_ALT`), gestion `NO_DATA_FOUND` / `DUP_VAL_ON_INDEX` |
| `DI_P_STAGING_VILLES` | Décision ligne à ligne pour S1 puis S2, journalisation |
| `DI_P_PAYS_GEO` | `MERGE` des pays présents seulement dans S1/S2 (`A_VERIFIER`, sans code), calcul de `SOURCES` |
| `DI_P_CONTINENTS` | `MERGE` des continents, rattachement si continent unique |
| `DI_P_VILLES` | Journalisation des doublons, `MERGE` des villes dédoublonnées |
| `DI_P_CONTROLES` | Signalements finaux + garde-fou anti-doublon |
| `DI_P_MAIN` | Orchestration, `COMMIT` final, `ROLLBACK` + relance de l'erreur en cas d'échec |

Ré-exécution : le journal est reconstruit, les tables cibles sont alimentées par `MERGE` → aucune duplication. La résolution ignore les pays ajoutés par `DI_P_PAYS_GEO` (`A_VERIFIER`) : ils restent journalisés « hors référentiel » à chaque relance, donc le journal est identique.

## 6. Requêtes analytiques (07)

- 2.2.1 a) pays par continent : `COUNT(DISTINCT ID_PAYS)`, pays sans continent groupés sous `(CONTINENT INCONNU)`.
- 2.2.1 b) villes par pays : `LEFT JOIN DI_VILLE` (pays sans ville = 0), `COUNT(DISTINCT ID_VILLE)`.
- 2.2.2 `ROLLUP(continent, pays)` puis `CUBE(continent, pays)` sur la vue `V_DI_PAYS_VILLES` ;
  `GROUPING_ID` → DETAIL / SOUS-TOTAL CONTINENT / TOTAL PAYS / TOTAL GENERAL ; `GROUPING()` distingue un sous-total (`*`) d'un continent réellement NULL.
- Tri : continent alphabétique (NULL en dernier), puis pays avec `NLSSORT(..., 'NLS_SORT=FRENCH')`.

### Résultats attendus *(réf. Python, non exécutés sous Oracle)*
- S1+S2 : 181 lignes → 174 acceptées, 7 rejetées.
- DI_PAYS : 59 (51 de S4 + 8 hors référentiels : SOUDAN, MALI, GABON, ETHIOPIE, IRAN, SYRIE, QATAR, IRAQ) ; 8 sans code ; 3 codes alternatifs.
- DI_VILLE : 53.
- Pays par continent : AFRIQUE 10, ASIE 8, EUROPE 7, continent inconnu 34.

## 7. Limites
- **Aucune exécution Oracle réalisée à ce jour** (disque plein, conteneur non démarré).
- Les correspondances orthographiques sont manuelles (issues du diagnostic A7/A8) ; de nouvelles données exigeraient de compléter `DI_MAP_CORRECTION`.
- `ID_LIGNE` de S2 = ROWID (S2 n'a pas de clé) : stable pour un chargement, pas entre deux chargements.
- S1 est considérée comme la référence ville→pays ; une erreur dans S1 se propagerait (ANDERLECK conservé, signalé).
- 34 pays restent sans continent : aucune source ne le fournit.
- Les noms de pays hors référentiel (IRAQ, ETHIOPIE…) sont conservés tels que dans la source (pas de nom arabe ni anglais inventé).
