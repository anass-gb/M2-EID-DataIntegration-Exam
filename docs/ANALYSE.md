# Analyse — Exercice 2 : Intégration de données hétérogènes (Phase 1)

## 1. Exigences (PDF, exercice 2)
- **2.1** À partir de `DataIntegration_CTRL.sql`, intégrer les sources dans une ou plusieurs tables de destination en détectant, gérant et traitant les anomalies.
- **2.2.1** Deux requêtes distinctes : nombre de pays par continent ; nombre de villes par pays.
- **2.2.2** Une même requête avec `ROLLUP`, puis avec `CUBE` (agrégats intermédiaires et globaux).
- Tri alphabétique par continent puis par pays.
- Le script indique : anomalies **intra-colonne, inter-colonnes, inter-lignes** ; chargement TXT via **SQL*Loader** (séparateur `;`).

## 2. Sources (comptages vérifiés sur les fichiers)

| # | Source | Schéma | Lignes |
|---|--------|--------|-------:|
| S1 | `GROUPE_VILLEPAYSCONTINENT` (INSERT) | ID NUMBER PK, VILLE, PAYS, CONTINENT VARCHAR2(50) | 50 |
| S2 | `GROUPE_VILLESPAYS` (INSERT) | COL1, COL2 VARCHAR2(50) — sans clé | 131 |
| S3 | `GROUPE_PAYSCONTINENTS` (INSERT) | ID VARCHAR2(5), CountryFrenchName, CountryEnglishName VARCHAR2(30) | 42 |
| S4 | `GROUPE_CSV_PAYS_LANGUES` (TXT UTF-8, CRLF, `;`) | Code_Country VARCHAR2(5) PK, Pays_French, Country-English, Country_Arabic VARCHAR2(50) | 51 |

Remarques de structure :
- La DDL de S4 n'est pas fournie (seulement décrite) ; `Country-English` n'est pas un identifiant Oracle valide → à renommer (`Country_English`) ou à mettre entre guillemets.
- S3 porte « CONTINENTS » dans son nom mais **n'a aucune colonne continent**. La seule source de continent est S1 (3 valeurs : AFRIQUE 20, EUROPE 21, ASIE 9).
- Le texte arabe (UTF-8) impose un jeu de caractères base AL32UTF8 et `CHARACTERSET UTF8` dans le fichier de contrôle.

## 3. Anomalies identifiées

### Intra-colonne
- Espaces parasites en tête/fin (S2 : 21 lignes, ex. `'   SOUSSE  '`, `'FRANCE           '`).
- Casse hétérogène (S2 : 51 lignes non majuscules, ex. `Paris`, `france`).
- Valeurs vides (S2 : 8 pays `''`).
- Fautes de frappe : `MADIRD`, `ANDERLECK`, `ALLEMANGNE`, `CÔTE D'VOIRE` (S1) ; `MARCHEILLE`, `PARYS`, `PARI`, `PARISI`, `SOUcE`, `VILETANEUSE`, `Dacar`, `Casablanka`, `TEERAN`, `BAGDADE`, `FRANC`, `Belgic`, `SENEGUAL`, `Marroc`, `Marok`, `IRA`, `YRAN`, `IRANE`, `TYRAN`, `ALEMANGNE` (S2).
- Variantes orthographiques : `EPINAY SUR SEINE` / `EPINAY-SUR-SEINE`, `JERBA` / `DJERBA`, `Brusselle` / `Bruxelles`.
- Langues mélangées : `Spain`, `ALGERIA`, `ITALIA`, `Egypt`, `CAIRO` ; abréviation `FR`.
- Accents : `ALGERIE` (S1/S2) vs `Algérie` (S3/S4).

### Inter-colonnes
- Ville rattachée au mauvais pays : `SOUSSE/Italie`, `DJERBA/France`, `Paris/Espagne`, `Dublin/ALEMANGNE`.
- Valeur de ville copiée dans la colonne pays : `ALGER/ALGER`.
- Continent discutable : `MOSCOU, RUSSIE, ASIE` (pays transcontinental) — à signaler, non corrigé.

### Inter-lignes
- Doublons exacts : S1 `DAKAR/SENEGAL` (ID 14 et 17) ; S2 131 lignes → 75 distinctes brutes → 61 après TRIM+UPPER (avant correction orthographique).
- Codes pays divergents S3 ↔ S4 pour le même pays : `GB1`/`SCT` (Écosse), `GB2`/`WLS` (Pays-de-Galles), `USA`/`US`.
- Pays présents dans S4 et absents de S3 : `ZA, SA, AU, CN, IN, IL, JO, CZ, UK` (+ codes ci-dessus).
- Recouvrement sémantique : `GB` Angleterre vs `UK` Royaume-Uni.
- Pays de S1/S2 absents du référentiel S4 : `SOUDAN, MALI, GABON, ETHIOPIE, IRAN, SYRIE, QATAR, IRAQ`.
- **Pays sans continent** : environ 33 des 51 pays du référentiel S4 n'apparaissent pas dans S1 → continent absent (liste exacte produite par requête en phase 2).

### Décisions de principe (à appliquer en phases suivantes)
- Corrections **non ambiguës** (TRIM, UPPER, suppression d'accents pour la comparaison, typos évidentes via table de correspondance explicite) : appliquées et journalisées.
- Cas **ambigus** (ville/pays contradictoires, `ALGER/ALGER`, `Paris/Espagne`, pays vide, `IRA`/`TYRAN`, Russie/Asie) : **rejetés ou marqués**, jamais corrigés silencieusement.
- Aucun continent inventé : les pays sans continent restent `NULL` et sont listés.

## 4. Modèle de destination proposé

```
DI_CONTINENT (id_continent PK, nom UNIQUE)
DI_PAYS      (code_pays PK, nom_fr UNIQUE, nom_en, nom_ar, id_continent FK NULL)
DI_VILLE     (id_ville PK, nom, code_pays FK NOT NULL, UNIQUE(nom, code_pays))
DI_MAP_CORRECTION (source, colonne, valeur_brute, valeur_corrigee, regle)   -- correspondances explicites
DI_LOG_ANOMALIE   (id, date, source, id_ligne, colonne, type [INTRA|INTER_COL|INTER_LIG],
                   valeur_brute, valeur_corrigee, action [CORRIGE|REJETE|SIGNALE], regle)
```
- Référentiel pays maître = S4 (le plus complet, 51 lignes, 3 langues) ; S3 sert à la réconciliation des codes.
- Continent = déduit de S1 ; `id_continent` nullable pour tracer les pays sans continent.
- Villes = union S1 ∪ S2 après nettoyage et dédoublonnage.
- Tables sources conservées intactes (staging), traitements en SQL + procédures PL/SQL journalisées.

## 5. Environnement
- Oracle : **aucun client** (`sqlplus`, `sqlldr`, `sql` absents), aucune instance active, aucun conteneur Oracle. `/opt/oracle` ne contient que des dossiers résiduels (admin/oradata).
- Docker disponible → option : image `gvenzl/oracle-free` (contient sqlplus + sqlldr).
- Git disponible ; `gh` authentifié ; dépôt distant non créé.
