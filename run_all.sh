#!/usr/bin/env bash
# Exécute run_all.sql dans le conteneur Oracle ; identifiants pris dans l'environnement du conteneur (.env non versionné).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p results
docker exec -i -e NLS_LANG=AMERICAN_AMERICA.AL32UTF8 -w /work di_oracle \
  bash -c 'sqlplus -S -L "$APP_USER/$APP_USER_PASSWORD@localhost/FREEPDB1" @run_all.sql' | tee results/run_all.log
