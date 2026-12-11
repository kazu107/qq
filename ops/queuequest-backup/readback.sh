#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
cd /var/lib/queuequest-backups
pattern='^qq-db-[0-9]{8}T[0-9]{6}Z-[a-f0-9]{8}\.cms$'
command=${SSH_ORIGINAL_COMMAND:-}
if [[ "$command" == list ]]; then
  shopt -s nullglob
  for path in qq-db-*.cms; do
    if [[ "$path" =~ $pattern && -f "$path" && ! -L "$path" ]]; then sha256sum -- "$path"; fi
  done
elif [[ "$command" == 'fetch '* ]]; then
  path=${command#fetch }
  [[ "$path" =~ $pattern && -f "$path" && ! -L "$path" ]]
  exec cat -- "$path"
else
  printf 'Supported operations: list or fetch <archive>\n' >&2
  exit 1
fi
