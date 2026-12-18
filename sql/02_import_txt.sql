-- 02_import_txt.sql : 4e source (TXT UTF-8, séparateur ';', fins de ligne CRLF) via SQL*Loader.
-- 'Country-English' (spec) n'est pas un identifiant Oracle valide -> COUNTRY_ENGLISH.
-- Longueurs en CHAR (et non en octets) : un caractère arabe occupe 2 octets en AL32UTF8.
BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE GROUPE_CSV_PAYS_LANGUES PURGE';
EXCEPTION WHEN OTHERS THEN IF SQLCODE <> -942 THEN RAISE; END IF;
END;
/
CREATE TABLE GROUPE_CSV_PAYS_LANGUES (
  CODE_COUNTRY    VARCHAR2(5) CONSTRAINT PK_CSV_PAYS_LANGUES PRIMARY KEY,
  PAYS_FRENCH     VARCHAR2(50 CHAR),
  COUNTRY_ENGLISH VARCHAR2(50 CHAR),
  COUNTRY_ARABIC  VARCHAR2(50 CHAR)
);

-- Identifiants lus dans l'environnement du shell (jamais écrits dans un fichier versionné).
HOST sqlldr userid="$APP_USER/$APP_USER_PASSWORD@localhost/FREEPDB1" control=/work/sql/import_pays_langues.ctl log=/tmp/import_pays_langues.log bad=/tmp/import_pays_langues.bad silent=header,feedback

PROMPT === Contrôle du volume TXT (attendu : 51) et de l'arabe ===
SELECT COUNT(*) nb, 51 attendu, COUNT(COUNTRY_ARABIC) nb_arabe,
       MAX(LENGTH(COUNTRY_ARABIC)) max_car, MAX(LENGTHB(COUNTRY_ARABIC)) max_octets
FROM GROUPE_CSV_PAYS_LANGUES;
SELECT CODE_COUNTRY, PAYS_FRENCH, COUNTRY_ARABIC FROM GROUPE_CSV_PAYS_LANGUES WHERE CODE_COUNTRY IN ('MA','US','TN');

DECLARE n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM GROUPE_CSV_PAYS_LANGUES;
  IF n <> 51 THEN RAISE_APPLICATION_ERROR(-20002, 'Volume TXT incorrect : '||n); END IF;
END;
/
