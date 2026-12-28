#!/bin/sh
set -e

# The SQLite database lives in /data, a volume that is mounted owned by root.
# Hand it to the app user, then drop root for good.
if [ "$(id -u)" = "0" ]; then
  mkdir -p /data
  chown -R nobody:nogroup /data
  exec setpriv --reuid=nobody --regid=nogroup --clear-groups "$@"
fi

exec "$@"
