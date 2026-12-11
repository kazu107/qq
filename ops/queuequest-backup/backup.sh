#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C
root=/opt/queuequest-backup
out=/var/lib/queuequest-backups
runtime=${RUNTIME_DIRECTORY:-/run/queuequest-backup}
[[ "$runtime" == /run/queuequest-backup ]]
id=$(</opt/queuequest-deploy/service-id)
[[ "$id" =~ ^[a-z0-9]{20,30}$ ]]
pg="postgres-$id"
[[ "$(docker inspect -f '{{.State.Running}} {{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.service"}}' "$pg")" == "true $id postgres" ]]
exec 9>"$out/.lock"
flock -n 9 || exit 0
work=$(mktemp -d "$runtime/qq.XXXXXXXX")
enc=
cleanup() {
  if [[ -n "$enc" ]]; then rm -f -- "$enc"; fi
  rm -f -- "$work/database.dump" "$work/tables.tsv" "$work/sha256sums" "$work/payload.tar"
  rmdir -- "$work"
}
trap cleanup EXIT

psql=(docker exec -i "$pg" psql -X -q -At -F $'\t' -w -U queuequest -d queuequest -v ON_ERROR_STOP=1)
# Keep the transaction open so both pg_dump and the row digests use the same snapshot.
coproc SNAPSHOT_DB { "${psql[@]}"; }
pid=$SNAPSHOT_DB_PID
in_fd=${SNAPSHOT_DB[1]}
out_fd=${SNAPSHOT_DB[0]}
printf 'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;\nSELECT pg_export_snapshot();\n' >&"$in_fd"
IFS= read -r -t 30 snapshot <&"$out_fd"
[[ "$snapshot" =~ ^[0-9A-Fa-f]+-[0-9A-Fa-f]+-[0-9]+$ ]]

docker exec "$pg" pg_dump -w -U queuequest -d queuequest --format=custom --no-owner --no-privileges --snapshot="$snapshot" --lock-wait-timeout=30s >"$work/database.dump"
test -s "$work/database.dump"
{
  printf "BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;\nSET TRANSACTION SNAPSHOT '%s';\n" "$snapshot"
  cat "$root/fingerprints.sql"
  printf '\nCOMMIT;\n'
} | "${psql[@]}" >"$work/tables.tsv"
printf 'ROLLBACK;\n\\q\n' >&"$in_fd"
wait "$pid"

tables=$(awk -F '\t' '
  NF!=3 || $1!~/^public[.]qq_[a-z0-9_]+$/ || $2!~/^[0-9]+$/ || length($3)!=32 || $3!~/^[0-9a-f]+$/ { bad=1 }
  END { if (bad) exit 1; print NR+0 }' "$work/tables.tsv")
[[ "$tables" -ge 11 ]]
for required in qq_accounts_users qq_cloud_saves qq_cloud_save_history qq_ranked_control; do
  grep -q $'^public\.'"$required"$'\t' "$work/tables.tsv"
done
# Save only encrypted archives on persistent storage. The dump stays in /run.
(
  cd "$work"
  sha256sum database.dump tables.tsv >sha256sums
  tar -cf payload.tar database.dump tables.tsv sha256sums
)
file="qq-db-$(date -u +%Y%m%dT%H%M%SZ)-$(openssl rand -hex 4).cms"
enc=$(mktemp "$out/.encrypt.XXXXXXXX")
openssl cms -encrypt -binary -aes-256-gcm -outform DER \
  -recip "$root/recipient.pem" -keyopt rsa_padding_mode:oaep -keyopt rsa_oaep_md:sha256 \
  -in "$work/payload.tar" -out "$enc"
test -s "$enc"
chgrp queuequest-backup-reader "$enc"
chmod 640 "$enc"
mv -T -- "$enc" "$out/$file"
enc=
find "$out" -maxdepth 1 -regextype posix-extended -type f \
  -regex '.*/qq-db-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}\.cms' -mtime +13 -delete
printf 'QUEUEQUEST_BACKUP_OK archive=%s tables=%s bytes=%s\n' "$file" "$tables" "$(wc -c <"$out/$file")"
