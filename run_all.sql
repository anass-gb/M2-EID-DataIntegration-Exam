-- Orchestration SQL*Plus. Phases 3+ (05..08) pas encore implémentées.
SET ECHO OFF FEEDBACK ON SERVEROUTPUT ON DEFINE OFF SQLBLANKLINES ON
SET PAGESIZE 200 LINESIZE 200 TRIMOUT ON TAB OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE
@@sql/01_sources.sql
@@sql/02_import_txt.sql
@@sql/03_detection_anomalies.sql
@@sql/04_destination.sql
EXIT
