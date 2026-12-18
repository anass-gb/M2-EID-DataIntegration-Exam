-- Orchestration (SQL*Plus / SQLcl). Les scripts sont vides tant que les phases 2+ ne sont pas implémentées.
SET ECHO ON SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE
@@sql/01_sources.sql
@@sql/02_import_txt.sql
@@sql/03_detection_anomalies.sql
@@sql/04_destination.sql
@@sql/05_nettoyage.sql
@@sql/06_integration_plsql.sql
@@sql/07_analyses.sql
@@sql/08_validation.sql
