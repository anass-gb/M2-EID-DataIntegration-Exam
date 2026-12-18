-- 05_nettoyage.sql : fonctions de standardisation + table de correspondances justifiées.
-- Principe : seules les corrections listées ici (ou déduites d'un référentiel source) sont appliquées.

-- Clé de comparaison (définie aussi en 03, redéfinie ici pour que 05 soit autonome).
CREATE OR REPLACE FUNCTION DI_NORM(p VARCHAR2) RETURN VARCHAR2 DETERMINISTIC IS
BEGIN
  RETURN REGEXP_REPLACE(
           TRANSLATE(UPPER(TRIM(p)), 'ÀÂÄÁÉÈÊËÎÏÍÔÖÓÙÛÜÚÇ''', 'AAAAEEEEIIIOOOUUUUC-'),
           '[[:space:]]+', '-');
END;
/

-- Forme d'affichage d'un nom : espaces supprimés aux bords, majuscules, séparateur unique '-'.
-- Les accents sont conservés (FÈS) ; ils sont ignorés seulement dans la clé DI_NORM.
CREATE OR REPLACE FUNCTION DI_CLEAN(p VARCHAR2) RETURN VARCHAR2 DETERMINISTIC IS
BEGIN
  RETURN REGEXP_REPLACE(UPPER(TRIM(p)), '[[:space:]]+', '-');
END;
/

-- Libellé des corrections de format appliquées par DI_CLEAN (pour le journal).
CREATE OR REPLACE FUNCTION DI_CATEGORIE_FORMAT(p VARCHAR2) RETURN VARCHAR2 DETERMINISTIC IS
  r VARCHAR2(30);
BEGIN
  IF p <> TRIM(p) THEN r := 'ESPACES'; END IF;
  IF TRIM(p) <> UPPER(TRIM(p)) THEN r := r || CASE WHEN r IS NOT NULL THEN '+' END || 'CASSE'; END IF;
  IF REGEXP_LIKE(TRIM(p), '[[:space:]]') THEN r := r || CASE WHEN r IS NOT NULL THEN '+' END || 'SEPARATEUR'; END IF;
  RETURN r;
END;
/

-- Correction explicite (NULL si aucune ; 'AMBIGU' via o_regle si la valeur doit être rejetée).
CREATE OR REPLACE PROCEDURE DI_MAPPER(p_domaine VARCHAR2, p_valeur VARCHAR2,
                                      o_corrigee OUT VARCHAR2, o_regle OUT VARCHAR2, o_justif OUT VARCHAR2) IS
BEGIN
  SELECT VALEUR_CORRIGEE, REGLE, JUSTIFICATION INTO o_corrigee, o_regle, o_justif
  FROM DI_MAP_CORRECTION WHERE DOMAINE = p_domaine AND VALEUR_CLE = DI_NORM(p_valeur);
EXCEPTION WHEN NO_DATA_FOUND THEN o_corrigee := NULL; o_regle := NULL; o_justif := NULL;
END;
/

-- Correspondances identifiées lors du diagnostic (03). MERGE => ré-exécutable sans doublon.
-- VILLE : VALEUR_CORRIGEE = forme d'affichage. PAYS : VALEUR_CORRIGEE = clé DI_NORM du nom français du référentiel.
MERGE INTO DI_MAP_CORRECTION m
USING (
  SELECT 'VILLE' d, 'MADIRD' k, 'MADRID' c, 'ORTHOGRAPHE' r, 'Inversion de lettres (S1 id 26) ; MADRID présent en S2 avec ESPAGNE' j FROM DUAL
  UNION ALL SELECT 'VILLE','PARYS','PARIS','ORTHOGRAPHE','Y au lieu de I ; pays FR = FRANCE, PARIS présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','PARI','PARIS','ORTHOGRAPHE','Troncature ; pays FRANCE, PARIS présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','PARISI','PARIS','ORTHOGRAPHE','Lettre ajoutée ; pays FRANCE, PARIS présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','MARCHEILLE','MARSEILLE','ORTHOGRAPHE','Faute phonétique CH/S ; pays FRANCE, MARSEILLE présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','VILETANEUSE','VILLETANEUSE','ORTHOGRAPHE','L manquant ; pays FRANCE, VILLETANEUSE présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','SOUCE','SOUSSE','ORTHOGRAPHE','Faute phonétique C/SS ; pays TUNISIE, SOUSSE présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','SOUSCE','SOUSSE','ORTHOGRAPHE','Faute phonétique SC/SS ; pays TUNISIE, SOUSSE présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','DACAR','DAKAR','ORTHOGRAPHE','C au lieu de K ; pays SENEGAL, DAKAR présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','CASABLANKA','CASABLANCA','ORTHOGRAPHE','K au lieu de C ; pays MAROC, CASABLANCA présent en S2' FROM DUAL
  UNION ALL SELECT 'VILLE','TEERAN','TEHERAN','ORTHOGRAPHE','H manquant ; pays IRAN, TEHERAN présent en S1' FROM DUAL
  UNION ALL SELECT 'VILLE','BAGDADE','BAGDAD','ORTHOGRAPHE','E ajouté ; pays IRAQ, BAGDAD présent 3 fois en S2' FROM DUAL
  UNION ALL SELECT 'VILLE','BRUSSELLE','BRUXELLES','VARIANTE','Forme néerlandaise approximative ; BRUXELLES présent en S1 (BELGIQUE)' FROM DUAL
  UNION ALL SELECT 'VILLE','JERBA','DJERBA','VARIANTE','Translittération concurrente ; DJERBA présent en S1 (TUNISIE)' FROM DUAL
  UNION ALL SELECT 'VILLE','CAIRO','CAIRE','LANGUE','Nom anglais ; CAIRE présent en S1 (EGYPTE)' FROM DUAL
  UNION ALL SELECT 'VILLE','DUBLIN',NULL,'AMBIGU','DUBLIN associé à ALEMANGNE (Allemagne) : contradiction ville/pays, aucune source ne permet de trancher' FROM DUAL
  UNION ALL SELECT 'PAYS','ALLEMANGNE','ALLEMAGNE','ORTHOGRAPHE','N ajouté ; Allemagne présent en S3/S4' FROM DUAL
  UNION ALL SELECT 'PAYS','ALEMANGNE','ALLEMAGNE','ORTHOGRAPHE','L manquant et N ajouté ; Allemagne présent en S3/S4' FROM DUAL
  UNION ALL SELECT 'PAYS','COTE-D-VOIRE','COTE-D-IVOIRE','ORTHOGRAPHE','I manquant ; Côte-d''Ivoire présent en S3/S4' FROM DUAL
  UNION ALL SELECT 'PAYS','FRANC','FRANCE','ORTHOGRAPHE','Troncature ; villes françaises (PARIS, VILLETANEUSE)' FROM DUAL
  UNION ALL SELECT 'PAYS','BELGIC','BELGIQUE','ORTHOGRAPHE','Faute phonétique ; Belgique présent en S3/S4' FROM DUAL
  UNION ALL SELECT 'PAYS','SENEGUAL','SENEGAL','ORTHOGRAPHE','U ajouté ; Sénégal présent en S3/S4' FROM DUAL
  UNION ALL SELECT 'PAYS','MARROC','MAROC','ORTHOGRAPHE','R doublé ; Maroc présent en S3/S4' FROM DUAL
  UNION ALL SELECT 'PAYS','MAROK','MAROC','ORTHOGRAPHE','K au lieu de C ; Maroc présent en S3/S4' FROM DUAL
  UNION ALL SELECT 'PAYS','IRANE','IRAN','ORTHOGRAPHE','E ajouté ; ville TEHERAN, IRAN présent en S1' FROM DUAL
  UNION ALL SELECT 'PAYS','YRAN','IRAN','ORTHOGRAPHE','Y au lieu de I ; ville TEHERAN, IRAN présent en S1' FROM DUAL
  UNION ALL SELECT 'PAYS','ITALIA','ITALIE','LANGUE','Nom italien ; Italie présent en S3/S4, ville ROME' FROM DUAL
  UNION ALL SELECT 'PAYS','IRA',NULL,'AMBIGU','Troncature : IRAN ou IRAQ (tous deux présents) ; non corrigé' FROM DUAL
  UNION ALL SELECT 'PAYS','TYRAN',NULL,'AMBIGU','Mot existant (tyran) ; rapprochement avec IRAN non certain' FROM DUAL
  UNION ALL SELECT 'PAYS','ALGER',NULL,'AMBIGU','Nom de ville dans la colonne pays (inter-colonnes) ; non corrigé' FROM DUAL
) s ON (m.DOMAINE = s.d AND m.VALEUR_CLE = s.k)
WHEN MATCHED THEN UPDATE SET m.VALEUR_CORRIGEE = s.c, m.REGLE = s.r, m.JUSTIFICATION = s.j
WHEN NOT MATCHED THEN INSERT (DOMAINE, VALEUR_CLE, VALEUR_CORRIGEE, REGLE, JUSTIFICATION) VALUES (s.d, s.k, s.c, s.r, s.j);
COMMIT;

-- Auto-contrôle des fonctions
DECLARE
  PROCEDURE chk(a VARCHAR2, b VARCHAR2) IS
  BEGIN IF NVL(a,'#') <> NVL(b,'#') THEN RAISE_APPLICATION_ERROR(-20010, 'Test KO : ['||a||'] <> ['||b||']'); END IF; END;
BEGIN
  chk(DI_CLEAN('  Epinay sur  Seine '), 'EPINAY-SUR-SEINE');
  chk(DI_CLEAN('Fès'), 'FÈS');
  chk(DI_NORM('Côte-d''Ivoire'), 'COTE-D-IVOIRE');
  chk(DI_NORM('CÔTE D''VOIRE'), 'COTE-D-VOIRE');
  chk(DI_NORM('États-Unis-d''Amérique'), 'ETATS-UNIS-D-AMERIQUE');
  chk(DI_CATEGORIE_FORMAT('   Paris x'), 'ESPACES+CASSE+SEPARATEUR');
  chk(DI_CATEGORIE_FORMAT('PARIS'), NULL);
END;
/

PROMPT === Correspondances chargées par règle ===
SELECT DOMAINE, REGLE, COUNT(*) nb FROM DI_MAP_CORRECTION GROUP BY DOMAINE, REGLE ORDER BY 1, 2;
