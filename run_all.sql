-- Orchestration SQL*Plus : import, diagnostic, modèle cible, nettoyage, intégration, analyses, validation.
SET ECHO OFF FEEDBACK ON SERVEROUTPUT ON DEFINE OFF SQLBLANKLINES ON
SET PAGESIZE 200 LINESIZE 200 TRIMOUT ON TAB OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE
@@sql/01_sources.sql
@@sql/02_import_txt.sql
@@sql/03_detection_anomalies.sql
@@sql/04_destination.sql
@@sql/05_nettoyage.sql
@@sql/06_integration_plsql.sql
@@sql/07_analyses.sql
@@sql/08_validation.sql
EXIT
