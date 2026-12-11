#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname -- "$0")"
reader=queuequest-backup-reader
reader_home="/var/lib/$reader"
root=/opt/queuequest-backup
out=/var/lib/queuequest-backups
key=$(tr -d '\r\n' <reader_ed25519.pub)
[[ "$key" =~ ^ssh-ed25519\ [A-Za-z0-9+/=]+(\ [A-Za-z0-9._@-]+)?$ ]]
openssl x509 -in recipient.pem -noout -checkend 86400 >/dev/null
if [[ -e "$root/recipient.pem" ]]; then
  cmp -s recipient.pem "$root/recipient.pem" || { echo 'Refusing to replace the active backup recipient.' >&2; exit 1; }
fi

if ! getent group "$reader" >/dev/null; then groupadd --system "$reader"; fi
if ! id "$reader" >/dev/null 2>&1; then
  useradd --system --gid "$reader" --home-dir "$reader_home" --no-create-home --shell /bin/sh "$reader"
fi
[[ "$(getent passwd "$reader" | cut -d: -f6,7)" == "$reader_home:/bin/sh" && "$(id -Gn "$reader")" == "$reader" ]]
install -d -o root -g root -m 755 "$reader_home" "$root"
install -d -o root -g "$reader" -m 750 "$reader_home/.ssh" "$out"
install -o root -g root -m 644 recipient.pem fingerprints.sql "$root/"
install -o root -g root -m 755 readback.sh "$root/"
install -o root -g root -m 700 backup.sh restore-test.sh "$root/"

auth=$(mktemp "$reader_home/.ssh/.authorized.XXXXXXXX")
trap 'rm -f -- "$auth"' EXIT
printf 'restrict,command="/opt/queuequest-backup/readback.sh" %s\n' "$key" >"$auth"
chgrp "$reader" "$auth"
chmod 640 "$auth"
mv -T -- "$auth" "$reader_home/.ssh/authorized_keys"
install -o root -g root -m 644 queuequest-db-backup.service queuequest-db-backup.timer /etc/systemd/system/
systemd-analyze verify /etc/systemd/system/queuequest-db-backup.{service,timer}
systemctl daemon-reload
