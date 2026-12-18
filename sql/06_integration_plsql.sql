-- 06_integration_plsql.sql : intégration journalisée des 4 sources dans DI_CONTINENT / DI_PAYS / DI_VILLE.
-- Priorités : S4 (TXT, 51 pays, 3 langues) = référentiel maître ; S3 = réconciliation des codes ;
-- S1 = seule source de continents et référence ville->pays ; S2 = occurrences ville/pays à contrôler.

-- Table de travail : une ligne par occurrence ville/pays des sources S1 et S2, avec la décision prise.
BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE DI_STG_VILLE PURGE';
EXCEPTION WHEN OTHERS THEN IF SQLCODE <> -942 THEN RAISE; END IF;
END;
/
CREATE TABLE DI_STG_VILLE (
  SOURCE        VARCHAR2(10) NOT NULL,
  ID_LIGNE      VARCHAR2(30) NOT NULL,
  VILLE_BRUTE   VARCHAR2(50 CHAR),
  PAYS_BRUT     VARCHAR2(50 CHAR),
  CONTINENT_BRUT VARCHAR2(50 CHAR),
  VILLE         VARCHAR2(50 CHAR),
  PAYS_CLE      VARCHAR2(50 CHAR),
  CONTINENT     VARCHAR2(50 CHAR),
  DECISION      VARCHAR2(10) NOT NULL CONSTRAINT CK_STG_DECISION CHECK (DECISION IN ('ACCEPTE','REJETE')),
  CONSTRAINT PK_DI_STG_VILLE PRIMARY KEY (SOURCE, ID_LIGNE)
);

CREATE OR REPLACE PROCEDURE DI_LOG(p_source VARCHAR2, p_id VARCHAR2, p_col VARCHAR2, p_type VARCHAR2,
                                   p_cat VARCHAR2, p_brut VARCHAR2, p_corr VARCHAR2, p_action VARCHAR2, p_regle VARCHAR2) IS
BEGIN
  INSERT INTO DI_LOG_ANOMALIE (SOURCE, ID_LIGNE, COLONNE, TYPE_ANOMALIE, CATEGORIE, VALEUR_BRUTE, VALEUR_CORRIGEE, ACTION, REGLE)
  VALUES (p_source, p_id, p_col, p_type, p_cat, p_brut, p_corr, p_action, SUBSTR(p_regle, 1, 200));
END;
/

-- 1. Référentiel pays : S4 puis fusion S3 (MERGE sur la clé normalisée du nom français).
CREATE OR REPLACE PROCEDURE DI_P_REFERENTIEL_PAYS IS
BEGIN
  MERGE INTO DI_PAYS p
  USING (SELECT TRIM(CODE_COUNTRY) code, UPPER(TRIM(PAYS_FRENCH)) nom_fr, DI_NORM(PAYS_FRENCH) cle,
                TRIM(COUNTRY_ENGLISH) nom_en, TRIM(COUNTRY_ARABIC) nom_ar
         FROM GROUPE_CSV_PAYS_LANGUES) s
  ON (p.NOM_FR_CLE = s.cle)
  WHEN MATCHED THEN UPDATE SET p.CODE_PAYS = s.code, p.NOM_FR = s.nom_fr, p.NOM_EN = s.nom_en, p.NOM_AR = s.nom_ar
  WHEN NOT MATCHED THEN INSERT (CODE_PAYS, NOM_FR, NOM_FR_CLE, NOM_EN, NOM_AR, SOURCES)
                        VALUES (s.code, s.nom_fr, s.cle, s.nom_en, s.nom_ar, 'S4');

  FOR r IN (SELECT TRIM(ID) code, CountryFrenchName nom_fr, CountryEnglishName nom_en, DI_NORM(CountryFrenchName) cle
            FROM GROUPE_PAYSCONTINENTS ORDER BY ID) LOOP
    DECLARE
      v DI_PAYS%ROWTYPE;
    BEGIN
      SELECT * INTO v FROM DI_PAYS WHERE NOM_FR_CLE = r.cle;
      IF v.CODE_PAYS <> r.code THEN
        UPDATE DI_PAYS SET CODE_ALT = r.code WHERE ID_PAYS = v.ID_PAYS;
        DI_LOG('S3', r.code, 'ID', 'INTER_LIG', 'CODE_PAYS_DIFFERENT', r.code, v.CODE_PAYS, 'CORRIGE',
               'Même pays ('||r.nom_fr||') codé '||v.CODE_PAYS||' en S4 : code S4 retenu (référentiel le plus complet), code S3 conservé dans CODE_ALT');
      END IF;
      IF DI_NORM(v.NOM_EN) <> DI_NORM(r.nom_en) THEN
        DI_LOG('S3', r.code, 'CountryEnglishName', 'INTER_LIG', 'NOM_EN_DIFFERENT', r.nom_en, v.NOM_EN, 'SIGNALE',
               'Nom anglais différent entre S3 et S4 ; nom S4 conservé');
      END IF;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        BEGIN
          INSERT INTO DI_PAYS (CODE_PAYS, NOM_FR, NOM_FR_CLE, NOM_EN, SOURCES)
          VALUES (r.code, UPPER(TRIM(r.nom_fr)), r.cle, TRIM(r.nom_en), 'S3');
          DI_LOG('S3', r.code, 'ID', 'INTER_LIG', 'PAYS_ABSENT_S4', r.nom_fr, NULL, 'SIGNALE', 'Pays présent en S3 uniquement ; intégré sans nom arabe');
        EXCEPTION WHEN DUP_VAL_ON_INDEX THEN
          DI_LOG('S3', r.code, 'ID', 'INTER_LIG', 'CODE_PAYS_CONFLIT', r.code, NULL, 'REJETE', 'Code déjà attribué à un autre pays');
        END;
    END;
  END LOOP;

  FOR r IN (SELECT CODE_PAYS, NOM_FR FROM DI_PAYS p
            WHERE NOT EXISTS (SELECT 1 FROM GROUPE_PAYSCONTINENTS s WHERE DI_NORM(s.CountryFrenchName) = p.NOM_FR_CLE)
              AND EXISTS (SELECT 1 FROM GROUPE_CSV_PAYS_LANGUES t WHERE DI_NORM(t.PAYS_FRENCH) = p.NOM_FR_CLE)
            ORDER BY CODE_PAYS) LOOP
    DI_LOG('S4', r.CODE_PAYS, 'CODE_COUNTRY', 'INTER_LIG', 'PAYS_ABSENT_S3', r.NOM_FR, NULL, 'SIGNALE', 'Pays présent en S4 uniquement ; conservé');
  END LOOP;
END;
/

-- Résolution d'un nom de pays brut vers la clé DI_PAYS.NOM_FR_CLE.
-- Recherche limitée au référentiel S3/S4 (STATUT = 'VALIDE') : un pays ajouté par DI_P_PAYS_GEO lors d'une
-- exécution précédente reste INCONNU, ce qui garantit un journal identique à chaque relance.
-- o_regle : IDENTIQUE, ORTHOGRAPHE/LANGUE/VARIANTE (table de correspondance), LANGUE_REF (nom anglais S4/S3),
--           ABREVIATION (code pays), AMBIGU, INCONNU (absent des référentiels), VIDE.
CREATE OR REPLACE PROCEDURE DI_RESOUDRE_PAYS(p_brut VARCHAR2, o_cle OUT VARCHAR2, o_regle OUT VARCHAR2, o_justif OUT VARCHAR2) IS
  v_corr VARCHAR2(60); v_regle VARCHAR2(30); v_justif VARCHAR2(400);
  v_cle  VARCHAR2(60) := DI_NORM(p_brut);
BEGIN
  o_cle := NULL; o_regle := NULL; o_justif := NULL;
  IF v_cle IS NULL THEN o_regle := 'VIDE'; RETURN; END IF;
  DI_MAPPER('PAYS', p_brut, v_corr, v_regle, v_justif);
  IF v_regle IS NOT NULL THEN
    o_cle := v_corr; o_regle := v_regle; o_justif := v_justif; RETURN;
  END IF;
  SELECT MAX(NOM_FR_CLE) INTO o_cle FROM DI_PAYS WHERE STATUT = 'VALIDE' AND NOM_FR_CLE = v_cle;
  IF o_cle IS NOT NULL THEN o_regle := 'IDENTIQUE'; RETURN; END IF;
  SELECT MAX(NOM_FR_CLE) INTO o_cle FROM DI_PAYS WHERE STATUT = 'VALIDE' AND DI_NORM(NOM_EN) = v_cle;
  IF o_cle IS NOT NULL THEN o_regle := 'LANGUE_REF'; o_justif := 'Nom anglais du référentiel (S3/S4)'; RETURN; END IF;
  IF LENGTH(v_cle) <= 3 THEN
    SELECT MAX(NOM_FR_CLE) INTO o_cle FROM DI_PAYS WHERE STATUT = 'VALIDE' AND v_cle IN (CODE_PAYS, CODE_ALT);
    IF o_cle IS NOT NULL THEN o_regle := 'ABREVIATION'; o_justif := 'Code pays du référentiel (S3/S4)'; RETURN; END IF;
  END IF;
  o_cle := v_cle; o_regle := 'INCONNU';
END;
/

-- 2. Occurrences ville/pays de S1 et S2 : nettoyage, contrôle, décision ligne par ligne, journalisation.
CREATE OR REPLACE PROCEDURE DI_P_STAGING_VILLES IS
  v_ville VARCHAR2(60); v_vregle VARCHAR2(30); v_vjustif VARCHAR2(400);
  v_pcle  VARCHAR2(60); v_pregle VARCHAR2(30); v_pjustif VARCHAR2(400);
  v_ref   VARCHAR2(60); v_nb NUMBER; v_decision VARCHAR2(10); v_type VARCHAR2(10);
BEGIN
  DELETE FROM DI_STG_VILLE;
  FOR r IN (SELECT 'S1' src, TO_CHAR(ID, 'FM000') id_ligne, VILLE, PAYS, CONTINENT FROM GROUPE_VILLEPAYSCONTINENT
            UNION ALL
            SELECT 'S2', ROWIDTOCHAR(ROWID), COL1, COL2, NULL FROM GROUPE_VILLESPAYS
            ORDER BY 1, 2) LOOP
    v_decision := 'ACCEPTE';

    -- Ville : format puis correspondance explicite
    IF DI_CATEGORIE_FORMAT(r.VILLE) IS NOT NULL THEN
      DI_LOG(r.src, r.id_ligne, 'VILLE', 'INTRA', DI_CATEGORIE_FORMAT(r.VILLE), r.VILLE, DI_CLEAN(r.VILLE), 'CORRIGE', 'Standardisation : TRIM, MAJUSCULES, séparateur -');
    END IF;
    v_ville := DI_CLEAN(r.VILLE);
    DI_MAPPER('VILLE', r.VILLE, v_ville, v_vregle, v_vjustif);
    IF v_vregle = 'AMBIGU' THEN
      DI_LOG(r.src, r.id_ligne, 'VILLE', 'INTER_COL', 'AMBIGU', r.VILLE||' / '||r.PAYS, NULL, 'REJETE', v_vjustif);
      v_decision := 'REJETE';
    ELSIF v_vregle IS NOT NULL THEN
      DI_LOG(r.src, r.id_ligne, 'VILLE', 'INTRA', v_vregle, r.VILLE, v_ville, 'CORRIGE', v_vjustif);
    ELSE
      v_ville := DI_CLEAN(r.VILLE);
    END IF;
    IF v_ville IS NULL AND v_decision = 'ACCEPTE' THEN
      DI_LOG(r.src, r.id_ligne, 'VILLE', 'INTRA', 'VALEUR_MANQUANTE', NULL, NULL, 'REJETE', 'Ville absente');
      v_decision := 'REJETE';
    END IF;

    -- Pays : résolution vers le référentiel
    DI_RESOUDRE_PAYS(r.PAYS, v_pcle, v_pregle, v_pjustif);
    IF v_decision = 'ACCEPTE' THEN
      IF v_pregle = 'VIDE' THEN
        -- Complétion seulement si la ville a un pays unique dans S1 (source de référence ville->pays)
        v_nb := 0; v_ref := NULL;
        FOR c IN (SELECT DISTINCT s.PAYS FROM GROUPE_VILLEPAYSCONTINENT s
                  WHERE DI_NORM(s.VILLE) = DI_NORM(v_ville)) LOOP
          DECLARE c_cle VARCHAR2(60); c_r VARCHAR2(30); c_j VARCHAR2(400);
          BEGIN
            DI_RESOUDRE_PAYS(c.PAYS, c_cle, c_r, c_j);
            IF v_ref IS NULL OR v_ref <> c_cle THEN v_nb := v_nb + 1; v_ref := c_cle; END IF;
          END;
        END LOOP;
        IF v_nb = 1 THEN
          v_pcle := v_ref;
          DI_LOG(r.src, r.id_ligne, 'PAYS', 'INTER_LIG', 'VALEUR_MANQUANTE', NULL, v_ref, 'CORRIGE',
                 'Pays complété : la ville '||v_ville||' a un seul pays dans S1');
        ELSE
          DI_LOG(r.src, r.id_ligne, 'PAYS', 'INTRA', 'VALEUR_MANQUANTE', NULL, NULL, 'REJETE',
                 'Pays absent et non déductible de S1 ('||v_nb||' candidat(s))');
          v_decision := 'REJETE';
        END IF;
      ELSIF v_pregle = 'AMBIGU' THEN
        DI_LOG(r.src, r.id_ligne, 'PAYS', 'INTRA', 'AMBIGU', r.PAYS, NULL, 'REJETE', v_pjustif);
        v_decision := 'REJETE';
      ELSE
        IF DI_CATEGORIE_FORMAT(r.PAYS) IS NOT NULL THEN
          DI_LOG(r.src, r.id_ligne, 'PAYS', 'INTRA', DI_CATEGORIE_FORMAT(r.PAYS), r.PAYS, DI_CLEAN(r.PAYS), 'CORRIGE', 'Standardisation : TRIM, MAJUSCULES, séparateur -');
        END IF;
        IF v_pregle IN ('ORTHOGRAPHE','LANGUE','VARIANTE','LANGUE_REF','ABREVIATION') THEN
          DI_LOG(r.src, r.id_ligne, 'PAYS', 'INTRA', v_pregle, r.PAYS, v_pcle, 'CORRIGE', v_pjustif);
        ELSIF v_pregle = 'INCONNU' THEN
          DI_LOG(r.src, r.id_ligne, 'PAYS', 'INTER_LIG', 'PAYS_HORS_REFERENTIEL', r.PAYS, v_pcle, 'SIGNALE',
                 'Pays absent de S3 et S4 : intégré sans code (statut A_VERIFIER)');
        END IF;
      END IF;
    END IF;

    -- Cohérence ville/pays : une occurrence S2 ne doit pas contredire S1 (référence ville->pays)
    IF v_decision = 'ACCEPTE' AND r.src = 'S2' THEN
      SELECT COUNT(*) INTO v_nb FROM DI_STG_VILLE
      WHERE SOURCE = 'S1' AND DECISION = 'ACCEPTE' AND DI_NORM(VILLE) = DI_NORM(v_ville);
      IF v_nb > 0 THEN
        SELECT COUNT(*) INTO v_nb FROM DI_STG_VILLE
        WHERE SOURCE = 'S1' AND DECISION = 'ACCEPTE' AND DI_NORM(VILLE) = DI_NORM(v_ville) AND PAYS_CLE = v_pcle;
        IF v_nb = 0 THEN
          DI_LOG(r.src, r.id_ligne, 'PAYS', 'INTER_COL', 'INCOHERENCE_VILLE_PAYS', r.VILLE||' / '||r.PAYS, NULL, 'REJETE',
                 'Ville connue en S1 sous un autre pays ; ni correction ni création d''homonyme sans preuve');
          v_decision := 'REJETE';
        END IF;
      END IF;
    END IF;

    INSERT INTO DI_STG_VILLE VALUES (r.src, r.id_ligne, r.VILLE, r.PAYS, r.CONTINENT,
      CASE WHEN v_decision = 'ACCEPTE' THEN v_ville END,
      CASE WHEN v_decision = 'ACCEPTE' THEN v_pcle END,
      CASE WHEN v_decision = 'ACCEPTE' THEN DI_CLEAN(r.CONTINENT) END, v_decision);
  END LOOP;
END;
/

-- 3. Pays présents uniquement dans les sources géographiques (S1/S2) : intégrés sans code ni nom inventé.
CREATE OR REPLACE PROCEDURE DI_P_PAYS_GEO IS
BEGIN
  MERGE INTO DI_PAYS p
  USING (SELECT DISTINCT PAYS_CLE cle FROM DI_STG_VILLE WHERE DECISION = 'ACCEPTE') s
  ON (p.NOM_FR_CLE = s.cle)
  WHEN NOT MATCHED THEN INSERT (NOM_FR, NOM_FR_CLE, SOURCES, STATUT) VALUES (s.cle, s.cle, '-', 'A_VERIFIER');

  -- Traçabilité : sources où chaque pays apparaît (recalculé à chaque exécution)
  UPDATE DI_PAYS p SET SOURCES =
    LTRIM(  CASE WHEN EXISTS (SELECT 1 FROM DI_STG_VILLE s WHERE s.SOURCE = 'S1' AND s.PAYS_CLE = p.NOM_FR_CLE) THEN ',S1' END
         || CASE WHEN EXISTS (SELECT 1 FROM DI_STG_VILLE s WHERE s.SOURCE = 'S2' AND s.PAYS_CLE = p.NOM_FR_CLE) THEN ',S2' END
         || CASE WHEN EXISTS (SELECT 1 FROM GROUPE_PAYSCONTINENTS s WHERE DI_NORM(s.CountryFrenchName) = p.NOM_FR_CLE) THEN ',S3' END
         || CASE WHEN EXISTS (SELECT 1 FROM GROUPE_CSV_PAYS_LANGUES s WHERE DI_NORM(s.PAYS_FRENCH) = p.NOM_FR_CLE) THEN ',S4' END, ',');
END;
/

-- 4. Continents (S1 uniquement) et rattachement pays -> continent. Aucun continent déduit hors S1.
CREATE OR REPLACE PROCEDURE DI_P_CONTINENTS IS
BEGIN
  MERGE INTO DI_CONTINENT c
  USING (SELECT DISTINCT CONTINENT nom FROM DI_STG_VILLE WHERE DECISION = 'ACCEPTE' AND CONTINENT IS NOT NULL) s
  ON (c.NOM = s.nom)
  WHEN NOT MATCHED THEN INSERT (NOM) VALUES (s.nom);

  FOR r IN (SELECT PAYS_CLE, COUNT(DISTINCT CONTINENT) nb, MAX(CONTINENT) cont
            FROM DI_STG_VILLE WHERE DECISION = 'ACCEPTE' AND CONTINENT IS NOT NULL GROUP BY PAYS_CLE) LOOP
    IF r.nb = 1 THEN
      UPDATE DI_PAYS SET ID_CONTINENT = (SELECT ID_CONTINENT FROM DI_CONTINENT WHERE NOM = r.cont)
      WHERE NOM_FR_CLE = r.PAYS_CLE;
    ELSE
      DI_LOG('S1', r.PAYS_CLE, 'CONTINENT', 'INTER_LIG', 'CONTINENTS_MULTIPLES', r.PAYS_CLE, NULL, 'SIGNALE',
             'Pays rattaché à plusieurs continents : continent laissé vide');
    END IF;
  END LOOP;
END;
/

-- 5. Villes : dédoublonnage (clé ville normalisée + pays) puis MERGE. Homonymes de pays différents = villes distinctes.
CREATE OR REPLACE PROCEDURE DI_P_VILLES IS
BEGIN
  FOR r IN (SELECT SOURCE, ID_LIGNE, VILLE, PAYS_CLE,
                   ROW_NUMBER() OVER (PARTITION BY DI_NORM(VILLE), PAYS_CLE ORDER BY SOURCE, ID_LIGNE) rn,
                   FIRST_VALUE(SOURCE||':'||ID_LIGNE) OVER (PARTITION BY DI_NORM(VILLE), PAYS_CLE ORDER BY SOURCE, ID_LIGNE) premier
            FROM DI_STG_VILLE WHERE DECISION = 'ACCEPTE') LOOP
    IF r.rn > 1 THEN
      DI_LOG(r.SOURCE, r.ID_LIGNE, 'VILLE+PAYS', 'INTER_LIG', 'DOUBLON', r.VILLE||' / '||r.PAYS_CLE, r.premier, 'REJETE',
             'Doublon (après nettoyage) de la ligne '||r.premier||' : fusionné, compté dans NB_OCCURRENCES');
    END IF;
  END LOOP;

  MERGE INTO DI_VILLE v
  USING (SELECT MIN(s.VILLE) KEEP (DENSE_RANK FIRST ORDER BY s.SOURCE, s.ID_LIGNE) nom, p.ID_PAYS,
                LISTAGG(DISTINCT s.SOURCE, ',') WITHIN GROUP (ORDER BY s.SOURCE) srcs, COUNT(*) nb
         FROM DI_STG_VILLE s JOIN DI_PAYS p ON p.NOM_FR_CLE = s.PAYS_CLE
         WHERE s.DECISION = 'ACCEPTE'
         GROUP BY DI_NORM(s.VILLE), p.ID_PAYS) s
  ON (v.NOM = s.nom AND v.ID_PAYS = s.ID_PAYS)
  WHEN MATCHED THEN UPDATE SET v.SOURCES = s.srcs, v.NB_OCCURRENCES = s.nb
  WHEN NOT MATCHED THEN INSERT (NOM, ID_PAYS, SOURCES, NB_OCCURRENCES) VALUES (s.nom, s.ID_PAYS, s.srcs, s.nb);
END;
/

-- 6. Contrôles et signalements finaux (aucune correction ici).
CREATE OR REPLACE PROCEDURE DI_P_CONTROLES IS
  v_nb NUMBER;
BEGIN
  FOR r IN (SELECT NVL(CODE_PAYS, '-') code, NOM_FR FROM DI_PAYS WHERE ID_CONTINENT IS NULL ORDER BY NOM_FR) LOOP
    DI_LOG('DI_PAYS', r.code, 'ID_CONTINENT', 'INTER_LIG', 'PAYS_SANS_CONTINENT', r.NOM_FR, NULL, 'SIGNALE',
           'Aucune source ne fournit le continent ; laissé NULL (non inventé)');
  END LOOP;
  FOR r IN (SELECT s.ID_LIGNE, s.VILLE_BRUTE FROM DI_STG_VILLE s WHERE s.SOURCE = 'S1' AND DI_NORM(s.VILLE) = 'ANDERLECK') LOOP
    DI_LOG('S1', r.ID_LIGNE, 'VILLE', 'INTRA', 'ORTHOGRAPHE_PROBABLE', r.VILLE_BRUTE, NULL, 'SIGNALE',
           'Orthographe usuelle ANDERLECHT absente des sources : non corrigé');
  END LOOP;
  FOR r IN (SELECT s.ID_LIGNE FROM DI_STG_VILLE s WHERE s.SOURCE = 'S1' AND s.PAYS_CLE = 'RUSSIE' AND s.CONTINENT = 'ASIE') LOOP
    DI_LOG('S1', r.ID_LIGNE, 'CONTINENT', 'INTER_COL', 'CONTINENT_DISCUTABLE', 'RUSSIE / ASIE', NULL, 'SIGNALE',
           'Pays transcontinental (Europe/Asie) : valeur source conservée');
  END LOOP;
  SELECT COUNT(*) INTO v_nb FROM DI_PAYS WHERE NOM_FR_CLE IN ('ANGLETERRE','ROYAUME-UNI');
  IF v_nb = 2 THEN
    DI_LOG('DI_PAYS', 'GB/UK', 'NOM_FR', 'INTER_LIG', 'RECOUVREMENT_PAYS', 'ANGLETERRE / ROYAUME-UNI', NULL, 'SIGNALE',
           'L''Angleterre fait partie du Royaume-Uni : deux entrées distinctes conservées comme dans S4');
  END IF;

  -- Garde-fous d'intégrité : doublons sur clés métier
  SELECT COUNT(*) INTO v_nb FROM (SELECT DI_NORM(NOM) k, ID_PAYS FROM DI_VILLE GROUP BY DI_NORM(NOM), ID_PAYS HAVING COUNT(*) > 1);
  IF v_nb > 0 THEN RAISE_APPLICATION_ERROR(-20020, 'Doublons de villes : '||v_nb); END IF;
END;
/

-- Procédure principale : ré-exécutable (journal reconstruit, tables cibles alimentées par MERGE).
CREATE OR REPLACE PROCEDURE DI_P_MAIN IS
BEGIN
  DELETE FROM DI_LOG_ANOMALIE;
  DI_P_REFERENTIEL_PAYS;
  DI_P_STAGING_VILLES;
  DI_P_PAYS_GEO;
  DI_P_CONTINENTS;
  DI_P_VILLES;
  DI_P_CONTROLES;
  COMMIT;
  DBMS_OUTPUT.PUT_LINE('Intégration terminée.');
EXCEPTION WHEN OTHERS THEN
  ROLLBACK;
  DBMS_OUTPUT.PUT_LINE('Echec intégration : '||SQLERRM);
  RAISE;
END;
/

PROMPT === Objets PL/SQL invalides (attendu : aucune ligne) ===
SELECT object_name, object_type FROM user_objects WHERE status <> 'VALID' AND object_name LIKE 'DI\_%' ESCAPE '\';

EXEC DI_P_MAIN
PROMPT === 2e exécution (test d'idempotence) ===
EXEC DI_P_MAIN

PROMPT === Volumes des tables finales ===
SELECT 'DI_CONTINENT' tab, COUNT(*) nb FROM DI_CONTINENT
UNION ALL SELECT 'DI_PAYS', COUNT(*) FROM DI_PAYS
UNION ALL SELECT 'DI_PAYS sans continent', COUNT(*) FROM DI_PAYS WHERE ID_CONTINENT IS NULL
UNION ALL SELECT 'DI_PAYS hors référentiel (A_VERIFIER)', COUNT(*) FROM DI_PAYS WHERE STATUT = 'A_VERIFIER'
UNION ALL SELECT 'DI_VILLE', COUNT(*) FROM DI_VILLE
UNION ALL SELECT 'DI_STG_VILLE acceptées', COUNT(*) FROM DI_STG_VILLE WHERE DECISION = 'ACCEPTE'
UNION ALL SELECT 'DI_STG_VILLE rejetées', COUNT(*) FROM DI_STG_VILLE WHERE DECISION = 'REJETE'
UNION ALL SELECT 'DI_MAP_CORRECTION', COUNT(*) FROM DI_MAP_CORRECTION
UNION ALL SELECT 'DI_LOG_ANOMALIE', COUNT(*) FROM DI_LOG_ANOMALIE;

PROMPT === Anomalies par type et décision ===
SELECT TYPE_ANOMALIE, ACTION, COUNT(*) nb FROM DI_LOG_ANOMALIE GROUP BY ROLLUP(TYPE_ANOMALIE, ACTION) ORDER BY 1, 2;
PROMPT === Anomalies par catégorie ===
SELECT CATEGORIE, ACTION, COUNT(*) nb FROM DI_LOG_ANOMALIE GROUP BY CATEGORIE, ACTION ORDER BY 1, 2;
PROMPT === Lignes rejetées ===
SELECT SOURCE, ID_LIGNE, CATEGORIE, VALEUR_BRUTE, REGLE FROM DI_LOG_ANOMALIE WHERE ACTION = 'REJETE' AND CATEGORIE <> 'DOUBLON' ORDER BY 1, 2;
