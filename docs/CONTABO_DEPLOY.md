# Contabo / Coolify production deployment

Production: `https://masterqueue.kazu107.xyz`. The `QueueQuest` Coolify project runs one web container and a dedicated PostgreSQL container. The public URL, OAuth callbacks, and R2 bucket do not change on deploys. The old Heroku service is retained offline, not a live rollback source.

## Release flow

1. Export the Web shell using `tools/build_web.ps1` for a game release and push the release commit to `main`.
2. GitHub Actions tests the commit and publishes its immutable PCK and release manifest to R2. Server-only and deployment changes also trigger publishing. Non-production branches cannot publish the production R2 pointer.
3. On the VPS, `queuequest-autodeploy.timer` polls about every two minutes. It requires both successful `main` workflow runs for the exact commit, validates the immutable manifest and PCK delivery, and builds the release from Git.
4. The container pins the Web shell and ranking verifier to that commit's R2 manifest. If there are active online rooms, the release waits for a later poll. Only the web container is replaced; PostgreSQL storage and other services are unchanged. Changes to account migrations must remain additive and backward-compatible. Rollback does not undo a database migration.
5. The new web container must pass health, account API, and public release-marker checks. If verification fails, the previous web image is restored and that commit is not retried automatically. Another commit can deploy normally.

## Maintenance

- PostgreSQL backup and isolated recovery checks are documented in [QueueQuest database backup](../ops/queuequest-backup/README.md). Web image rollback is separate from database recovery.
- Status checks and Discord notifications are documented in [QueueQuest operational alerts](../ops/queuequest-monitor/README.md).
- `curl -fsS https://masterqueue.kazu107.xyz/contabo-release.json` reports the running commit and manifest.
- `systemctl status queuequest-autodeploy.timer` shows the schedule; `journalctl -u queuequest-autodeploy.service` shows outcomes. Run one normal check immediately with `systemctl start queuequest-autodeploy.service`.
- A failed deployment is held in `/opt/queuequest-deploy/failed-commit`. Review the failure and the state of the web image before clearing the marker and retrying. The tagged image `queuequest-release:rollback` is retained locally.
- Pause new releases with `systemctl stop queuequest-autodeploy.timer` before a manual rollback. Use the web-only Compose command for the QueueQuest service; do not stop/recreate its database or restore an old database snapshot as part of a web rollback.
- The VPS installation uses the files in `deploy/contabo/` and a root-owned service ID at `/opt/queuequest-deploy/service-id`. Changes to the worker script or systemd units must be reviewed and installed through SSH; the polling worker does not replace itself.
- `/opt/queuequest-deploy/runtime/<version>/` contains the verified native Godot executable and `godot.sha256`. Seed a new runtime before changing `QQ_GODOT_VERSION` in the Dockerfile, using the same official digest validation as `server/ranking/install-runtime.js`. Application images do not need to download Godot on redeploy.
- No public Coolify endpoint, GitHub SSH key or deploy token is installed. Git and the Actions API are read anonymously. The existing runtime credentials stay on the VPS.
