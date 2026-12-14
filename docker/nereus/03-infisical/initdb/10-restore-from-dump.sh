#!/usr/bin/env bash
# Runs once, when the postgres image initialises an empty data volume. It
# restores the newest pg_dump from the backup dataset, so a new volume (a
# Postgres major upgrade, a rebuilt host) comes up with Infisical's data
# instead of an empty database that the backend would then fill with a fresh
# schema.
#
# This runs as the postgres user, which can't read the backup dataset (mode
# 700, owned by truenas_admin). db's entrypoint runs as root first and copies
# the newest dump to /tmp/restore.dump for it.
#
# The image's init server listens on the socket only, and db's healthcheck
# goes over TCP, so the backend can't connect until this has finished.
#
# On any failure the half-restored data directory is wiped before exiting, so
# the next container start runs init (and this restore) again, rather than
# starting Postgres on a partial copy.
#
# ALLOW_EMPTY_INIT=true (in db's environment): start with an empty database
# when there is no dump. Only for a brand-new install.
set -euo pipefail

fail() {
  echo "restore: $*" >&2
  echo "restore: removing the partial data directory so init runs again" >&2
  pg_ctl -D "$PGDATA" -m fast -w stop || true
  find "$PGDATA" -mindepth 1 -delete || true
  exit 1
}
trap 'fail "failed at line $LINENO"' ERR

dump=/tmp/restore.dump
source="$(cat /tmp/restore.dump.source 2>/dev/null || echo "$dump")"

if [ ! -e "$dump" ]; then
  if [ "${ALLOW_EMPTY_INIT:-false}" = "true" ]; then
    echo "restore: no dump in /backups, ALLOW_EMPTY_INIT=true, starting empty"
    exit 0
  fi
  fail "no infisical-*.dump in /backups; set ALLOW_EMPTY_INIT=true for a new install"
fi
[ -s "$dump" ] || fail "$source is empty"

echo "restore: restoring $source into $POSTGRES_DB"
pg_restore --list "$dump" > /dev/null
pg_restore --exit-on-error --no-owner --role="$POSTGRES_USER" \
  --username="$POSTGRES_USER" --dbname="$POSTGRES_DB" "$dump"
psql -v ON_ERROR_STOP=1 --username="$POSTGRES_USER" --dbname="$POSTGRES_DB" \
  --command='ANALYZE;'
echo "restore: done, restored $source"
