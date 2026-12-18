-- 03_detection_anomalies.sql : DIAGNOSTIC UNIQUEMENT (aucune donnée modifiée).
-- Note Oracle : '' est stocké comme NULL ; les pays vides de la source apparaissent donc en NULL.

-- Clé de comparaison : majuscules, sans espaces aux bords, sans accents, espaces internes -> '-'.
-- Sert à rapprocher les valeurs, jamais à les remplacer.
CREATE OR REPLACE FUNCTION DI_NORM(p VARCHAR2) RETURN VARCHAR2 DETERMINISTIC IS
BEGIN
  RETURN REGEXP_REPLACE(
           TRANSLATE(UPPER(TRIM(p)), 'ÀÂÄÁÉÈÊËÎÏÍÔÖÓÙÛÜÚÇ''', 'AAAAEEEEIIIOOOUUUUC-'),
           '[[:space:]]+', '-');
END;
/

-- Référentiel pays consolidé S3 ∪ S4 (lecture seule)
CREATE OR REPLACE VIEW V_DIAG_REF_PAYS AS
SELECT 'S4_TXT' src, CODE_COUNTRY code, PAYS_FRENCH nom_fr, COUNTRY_ENGLISH nom_en,
       DI_NORM(PAYS_FRENCH) k_fr, DI_NORM(COUNTRY_ENGLISH) k_en FROM GROUPE_CSV_PAYS_LANGUES
UNION ALL
SELECT 'S3_PAYSCONT', ID, CountryFrenchName, CountryEnglishName,
       DI_NORM(CountryFrenchName), DI_NORM(CountryEnglishName) FROM GROUPE_PAYSCONTINENTS;

-- Toutes les occurrences ville/pays brutes des deux sources villes
CREATE OR REPLACE VIEW V_DIAG_VILLES AS
SELECT 'S1_VPC' src, TO_CHAR(ID) id_ligne, VILLE, PAYS, CONTINENT FROM GROUPE_VILLEPAYSCONTINENT
UNION ALL
SELECT 'S2_VP', ROWIDTOCHAR(ROWID), COL1, COL2, NULL FROM GROUPE_VILLESPAYS;

SET PAGESIZE 200 LINESIZE 200
COLUMN src FORMAT A12
COLUMN ville FORMAT A35
COLUMN pays FORMAT A25

PROMPT ===== A1. INTER-LIGNES : doublons exacts =====
SELECT 'S1_VPC' src, VILLE, PAYS, CONTINENT, COUNT(*) nb FROM GROUPE_VILLEPAYSCONTINENT
GROUP BY VILLE, PAYS, CONTINENT HAVING COUNT(*) > 1
UNION ALL
SELECT 'S2_VP', COL1, COL2, NULL, COUNT(*) FROM GROUPE_VILLESPAYS
GROUP BY COL1, COL2 HAVING COUNT(*) > 1
ORDER BY 1, 5 DESC, 2;

PROMPT ===== A2. INTER-LIGNES : volumes bruts / distincts / distincts normalisés (S2) =====
SELECT COUNT(*) brut,
       COUNT(DISTINCT COL1||'|'||COL2) distinct_brut,
       COUNT(DISTINCT DI_NORM(COL1)||'|'||DI_NORM(COL2)) distinct_normalise
FROM GROUPE_VILLESPAYS;

PROMPT ===== A3. INTRA-COLONNE : valeurs NULL / vides =====
SELECT 'S1_VPC' src, COUNT(*)-COUNT(VILLE) null_ville, COUNT(*)-COUNT(PAYS) null_pays, COUNT(*)-COUNT(CONTINENT) null_continent FROM GROUPE_VILLEPAYSCONTINENT
UNION ALL SELECT 'S2_VP', COUNT(*)-COUNT(COL1), COUNT(*)-COUNT(COL2), NULL FROM GROUPE_VILLESPAYS
UNION ALL SELECT 'S3_PAYSCONT', COUNT(*)-COUNT(ID), COUNT(*)-COUNT(CountryFrenchName), COUNT(*)-COUNT(CountryEnglishName) FROM GROUPE_PAYSCONTINENTS
UNION ALL SELECT 'S4_TXT', COUNT(*)-COUNT(CODE_COUNTRY), COUNT(*)-COUNT(PAYS_FRENCH), COUNT(*)-COUNT(COUNTRY_ARABIC) FROM GROUPE_CSV_PAYS_LANGUES;
SELECT src, id_ligne, VILLE FROM V_DIAG_VILLES WHERE PAYS IS NULL ORDER BY 1, 3;

PROMPT ===== A4. INTRA-COLONNE : espaces inutiles =====
SELECT src, id_ligne, '['||VILLE||']' ville, '['||PAYS||']' pays FROM V_DIAG_VILLES
WHERE VILLE <> TRIM(VILLE) OR PAYS <> TRIM(PAYS) OR REGEXP_LIKE(VILLE||PAYS, '[[:space:]]{2,}')
ORDER BY 1, 3;

PROMPT ===== A5. INTRA-COLONNE : casse non standard (référence = MAJUSCULES, comme S1) =====
SELECT src, VILLE, PAYS, COUNT(*) nb FROM V_DIAG_VILLES
WHERE TRIM(VILLE) <> UPPER(TRIM(VILLE)) OR TRIM(PAYS) <> UPPER(TRIM(PAYS))
GROUP BY src, VILLE, PAYS ORDER BY 1, 2;

PROMPT ===== A6. INTRA-COLONNE : variantes d'écriture d'une même ville (même clé hors tirets) =====
SELECT REPLACE(DI_NORM(VILLE), '-') cle, LISTAGG(DISTINCT '['||VILLE||']', ' ') WITHIN GROUP (ORDER BY '['||VILLE||']') variantes, COUNT(*) nb
FROM V_DIAG_VILLES GROUP BY REPLACE(DI_NORM(VILLE), '-')
HAVING COUNT(DISTINCT VILLE) > 1 ORDER BY 1;

PROMPT ===== A7. INTRA-COLONNE : fautes d'orthographe probables sur les villes =====
PROMPT (ville absente de S1 mais très proche d'une ville S1 : Jaro-Winkler >= 85)
WITH s2 AS (SELECT DISTINCT DI_NORM(COL1) v FROM GROUPE_VILLESPAYS),
     s1 AS (SELECT DISTINCT DI_NORM(VILLE) v FROM GROUPE_VILLEPAYSCONTINENT)
SELECT s2.v ville_suspecte, s1.v proche_de, UTL_MATCH.JARO_WINKLER_SIMILARITY(s2.v, s1.v) score
FROM s2 JOIN s1 ON s2.v <> s1.v AND UTL_MATCH.JARO_WINKLER_SIMILARITY(s2.v, s1.v) >= 85
WHERE s2.v NOT IN (SELECT v FROM s1)
UNION ALL
SELECT a.v, b.v, UTL_MATCH.JARO_WINKLER_SIMILARITY(a.v, b.v)
FROM s1 a JOIN s1 b ON a.v < b.v AND UTL_MATCH.JARO_WINKLER_SIMILARITY(a.v, b.v) >= 90
ORDER BY 1;

PROMPT ===== A8. Pays des sources villes : correspondance avec le référentiel S3 ∪ S4 =====
PROMPT statut : EXACT_FR / ENGLISH (variante linguistique) / PROCHE (faute probable) / ABSENT / NULL
WITH p AS (SELECT PAYS, DI_NORM(PAYS) k, COUNT(*) nb, LISTAGG(DISTINCT src, ',') WITHIN GROUP (ORDER BY src) srcs
           FROM V_DIAG_VILLES GROUP BY PAYS, DI_NORM(PAYS)),
     m AS (SELECT p.*,
             (SELECT MAX(r.nom_fr) FROM V_DIAG_REF_PAYS r WHERE r.k_fr = p.k) exact_fr,
             (SELECT MAX(r.nom_fr) FROM V_DIAG_REF_PAYS r WHERE r.k_en = p.k) exact_en,
             (SELECT MAX(r.nom_fr) KEEP (DENSE_RANK LAST ORDER BY UTL_MATCH.JARO_WINKLER_SIMILARITY(r.k_fr, p.k))
                FROM V_DIAG_REF_PAYS r WHERE UTL_MATCH.JARO_WINKLER_SIMILARITY(r.k_fr, p.k) >= 85) proche
           FROM p)
SELECT '['||PAYS||']' pays, srcs, nb,
       CASE WHEN PAYS IS NULL THEN 'NULL'
            WHEN exact_fr IS NOT NULL THEN 'EXACT_FR'
            WHEN exact_en IS NOT NULL THEN 'ENGLISH'
            WHEN proche  IS NOT NULL THEN 'PROCHE'
            ELSE 'ABSENT' END statut,
       COALESCE(exact_fr, exact_en, proche) candidat_ref
FROM m ORDER BY statut, pays;

PROMPT ===== A9. INTER-COLONNES : même ville rattachée à plusieurs pays =====
SELECT DI_NORM(VILLE) ville, LISTAGG(DISTINCT '['||PAYS||']', ' ') WITHIN GROUP (ORDER BY '['||PAYS||']') pays_observes,
       COUNT(DISTINCT DI_NORM(PAYS)) nb_pays
FROM V_DIAG_VILLES WHERE PAYS IS NOT NULL
GROUP BY DI_NORM(VILLE) HAVING COUNT(DISTINCT DI_NORM(PAYS)) > 1 ORDER BY 1;

PROMPT ===== A10. INTER-COLONNES : ville S2 dont le pays diffère du pays S1 de la même ville =====
SELECT v.COL1 ville, v.COL2 pays_s2, s.PAYS pays_s1, COUNT(*) nb
FROM GROUPE_VILLESPAYS v JOIN GROUPE_VILLEPAYSCONTINENT s ON DI_NORM(v.COL1) = DI_NORM(s.VILLE)
WHERE v.COL2 IS NOT NULL AND DI_NORM(v.COL2) <> DI_NORM(s.PAYS)
GROUP BY v.COL1, v.COL2, s.PAYS ORDER BY 1;

PROMPT ===== A11. INTER-COLONNES : pays / continent (S1) — un pays doit avoir un seul continent =====
SELECT PAYS, LISTAGG(DISTINCT CONTINENT, ',') WITHIN GROUP (ORDER BY CONTINENT) continents, COUNT(*) nb_villes
FROM GROUPE_VILLEPAYSCONTINENT GROUP BY PAYS ORDER BY continents, PAYS;
PROMPT A signaler (non corrigé) : RUSSIE est classée ASIE alors qu'elle est transcontinentale.

PROMPT ===== A12. INTER-LIGNES : codes pays S3 vs S4 pour un même pays =====
SELECT COALESCE(a.nom_fr, b.nom_fr) nom_fr, a.code code_s3, b.code code_s4,
       CASE WHEN a.code IS NULL THEN 'ABSENT_S3' WHEN b.code IS NULL THEN 'ABSENT_S4'
            WHEN a.code <> b.code THEN 'CODE_DIFFERENT'
            WHEN a.nom_en <> b.nom_en THEN 'NOM_EN_DIFFERENT' END anomalie
FROM (SELECT * FROM V_DIAG_REF_PAYS WHERE src = 'S3_PAYSCONT') a
FULL JOIN (SELECT * FROM V_DIAG_REF_PAYS WHERE src = 'S4_TXT') b ON a.k_fr = b.k_fr
WHERE a.code IS NULL OR b.code IS NULL OR a.code <> b.code OR a.nom_en <> b.nom_en
ORDER BY anomalie, 1;
PROMPT A signaler (non corrigé) : GB Angleterre et UK Royaume-Uni se recouvrent.

PROMPT ===== A13. Pays du référentiel S3 ∪ S4 SANS CONTINENT (absents de S1, la seule source de continent) =====
SELECT r.code, r.nom_fr FROM V_DIAG_REF_PAYS r
WHERE r.src = 'S4_TXT'
  AND NOT EXISTS (SELECT 1 FROM GROUPE_VILLEPAYSCONTINENT s WHERE DI_NORM(s.PAYS) = r.k_fr)
UNION
SELECT r.code, r.nom_fr FROM V_DIAG_REF_PAYS r
WHERE r.src = 'S3_PAYSCONT'
  AND NOT EXISTS (SELECT 1 FROM V_DIAG_REF_PAYS t WHERE t.src = 'S4_TXT' AND t.k_fr = r.k_fr)
  AND NOT EXISTS (SELECT 1 FROM GROUPE_VILLEPAYSCONTINENT s WHERE DI_NORM(s.PAYS) = r.k_fr)
ORDER BY 2;
PROMPT Remarque : correspondance exacte (normalisée). ALLEMANGNE et CÔTE D'VOIRE (S1) ne sont rattachés qu'après correction (phase 3).
SELECT COUNT(*) nb_pays_ref_sans_continent FROM V_DIAG_REF_PAYS r
WHERE r.src = 'S4_TXT' AND NOT EXISTS (SELECT 1 FROM GROUPE_VILLEPAYSCONTINENT s WHERE DI_NORM(s.PAYS) = r.k_fr);

PROMPT ===== A14. Pays des sources villes ABSENTS des référentiels S3 et S4 (ni FR ni EN, avant correction) =====
SELECT DISTINCT PAYS, DI_NORM(PAYS) cle FROM V_DIAG_VILLES v
WHERE PAYS IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM V_DIAG_REF_PAYS r WHERE r.k_fr = DI_NORM(v.PAYS) OR r.k_en = DI_NORM(v.PAYS))
ORDER BY 2;
