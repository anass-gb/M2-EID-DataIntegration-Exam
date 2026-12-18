-- 07_analyses.sql : requêtes de l'exercice 2.2 sur les tables intégrées.
-- Tri alphabétique français (accents : ÉCOSSE avec les E) ; pays sans continent conservés sous "(CONTINENT INCONNU)".
SET PAGESIZE 300 LINESIZE 160
COLUMN continent FORMAT A22
COLUMN pays FORMAT A30
COLUMN niveau FORMAT A28

CREATE OR REPLACE VIEW V_DI_PAYS_VILLES AS
SELECT c.NOM continent, p.ID_PAYS, p.NOM_FR pays, v.ID_VILLE
FROM DI_PAYS p
LEFT JOIN DI_CONTINENT c ON c.ID_CONTINENT = p.ID_CONTINENT
LEFT JOIN DI_VILLE v ON v.ID_PAYS = p.ID_PAYS;

PROMPT ===== 2.2.1 a) Nombre de pays par continent =====
SELECT NVL(c.NOM, '(CONTINENT INCONNU)') continent, COUNT(DISTINCT p.ID_PAYS) nb_pays
FROM DI_PAYS p LEFT JOIN DI_CONTINENT c ON c.ID_CONTINENT = p.ID_CONTINENT
GROUP BY c.NOM
ORDER BY c.NOM NULLS LAST;

PROMPT ===== 2.2.1 b) Nombre de villes par pays (pays sans ville inclus, 0) =====
SELECT NVL(c.NOM, '(CONTINENT INCONNU)') continent, p.NOM_FR pays, COUNT(DISTINCT v.ID_VILLE) nb_villes
FROM DI_PAYS p
LEFT JOIN DI_CONTINENT c ON c.ID_CONTINENT = p.ID_CONTINENT
LEFT JOIN DI_VILLE v ON v.ID_PAYS = p.ID_PAYS
GROUP BY c.NOM, p.NOM_FR
ORDER BY c.NOM NULLS LAST, NLSSORT(p.NOM_FR, 'NLS_SORT=FRENCH');

PROMPT ===== 2.2.2 a) ROLLUP(continent, pays) : détail, sous-total par continent, total général =====
SELECT CASE GROUPING_ID(continent, pays)
         WHEN 0 THEN 'DETAIL' WHEN 1 THEN 'SOUS-TOTAL CONTINENT' WHEN 3 THEN 'TOTAL GENERAL' END niveau,
       CASE WHEN GROUPING(continent) = 1 THEN '*'
            ELSE NVL(continent, '(CONTINENT INCONNU)') END continent,
       CASE WHEN GROUPING(pays) = 1 THEN '*' ELSE pays END pays,
       COUNT(DISTINCT ID_PAYS) nb_pays,
       COUNT(DISTINCT ID_VILLE) nb_villes
FROM V_DI_PAYS_VILLES
GROUP BY ROLLUP(continent, pays)
ORDER BY GROUPING(continent), continent NULLS LAST, GROUPING(pays), NLSSORT(pays, 'NLS_SORT=FRENCH');

PROMPT ===== 2.2.2 b) CUBE(continent, pays) : + total par pays tous continents confondus =====
SELECT CASE GROUPING_ID(continent, pays)
         WHEN 0 THEN 'DETAIL' WHEN 1 THEN 'SOUS-TOTAL CONTINENT'
         WHEN 2 THEN 'TOTAL PAYS (TOUS CONTINENTS)' WHEN 3 THEN 'TOTAL GENERAL' END niveau,
       CASE WHEN GROUPING(continent) = 1 THEN '*'
            ELSE NVL(continent, '(CONTINENT INCONNU)') END continent,
       CASE WHEN GROUPING(pays) = 1 THEN '*' ELSE pays END pays,
       COUNT(DISTINCT ID_PAYS) nb_pays,
       COUNT(DISTINCT ID_VILLE) nb_villes
FROM V_DI_PAYS_VILLES
GROUP BY CUBE(continent, pays)
ORDER BY GROUPING(continent), continent NULLS LAST, GROUPING(pays), NLSSORT(pays, 'NLS_SORT=FRENCH');
