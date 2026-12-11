#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C
root=/opt/queuequest-backup
work=$(mktemp -d /dev/shm/qq-restore.XXXXXXXX)
container=
cleanup() {
  if [[ -n "$container" ]]; then docker rm -f -v "$container" >/dev/null; fi
  rm -f -- "$work/payload.tar" "$work/database.dump" "$work/tables.tsv" "$work/sha256sums" "$work/restored.tsv"
  rmdir -- "$work"
}
trap cleanup EXIT

# Input is a fully authenticated, already-decrypted archive from the recovery PC.
cat >"$work/payload.tar"
cd "$work"
diff -u <(printf 'database.dump\nsha256sums\ntables.tsv\n') <(tar -tf payload.tar | sort)
for name in database.dump tables.tsv sha256sums; do tar -xOf payload.tar "$name" >"$name"; done
grep -Exq '[0-9a-f]{64}  database\.dump' sha256sums
grep -Exq '[0-9a-f]{64}  tables\.tsv' sha256sums
[[ "$(wc -l <sha256sums)" -eq 2 ]]
sha256sum --check --strict sha256sums

container=$(docker run -d --network none --tmpfs /var/lib/postgresql/data:rw,nosuid,size=512m \
  --label queuequest.role=disposable-restore-test --memory 700m --pids-limit 96 \
  -e POSTGRES_USER=qq_restore -e POSTGRES_DB=qq_restore -e POSTGRES_HOST_AUTH_METHOD=trust postgres:16-bookworm)
for i in {1..40}; do
  # The entrypoint starts a temporary server before switching to the real one.
  if docker exec "$container" cat /proc/1/comm | grep -qx postgres &&
     docker exec "$container" pg_isready -q -U qq_restore -d qq_restore; then break; fi
  sleep 1
done
docker exec -i "$container" pg_restore -w --exit-on-error --single-transaction --no-owner --no-privileges \
  -U qq_restore -d qq_restore <database.dump
{
  printf 'BEGIN READ ONLY;\n'
  cat "$root/fingerprints.sql"
  printf '\nCOMMIT;\n'
} | docker exec -i "$container" psql -X -q -At -F $'\t' -w -U qq_restore -d qq_restore -v ON_ERROR_STOP=1 >restored.tsv
cmp -s tables.tsv restored.tsv || { echo 'Restored table contents do not match the original snapshot.' >&2; exit 1; }
printf 'QUEUEQUEST_RESTORE_OK tables=%s rows=%s\n' "$(wc -l <restored.tsv)" "$(awk -F '\t' '{n+=$2} END {print n+0}' restored.tsv)"
