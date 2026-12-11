# QueueQuest DB バックアップと復元テスト

この仕組みはContabo上のQueueQuest専用PostgreSQLだけを対象にします。既存の他アプリ、Cloudflare R2、公開ルート、ランキング設定には触れません。バックアップは論理ダンプで、任意時刻に戻すWALアーカイブではありません。

## スケジュールと保存先

- VPSの`queuequest-db-backup.timer`が毎日03:45 JSTに実行します。暗号化済みの約14日分を`/var/lib/queuequest-backups`に残します。ダンプの平文は`/run`にのみ一時作成します。
- PCのWindowsタスク`QueueQuestBackupPull`が毎日04:15 JSTとサインイン時に、未取得の世代を`%LOCALAPPDATA%\QueueQuestBackup\archives`にコピーします。SHA-256を照合して取得が正常に終わった後、ファイル名のUTC時刻で最新30世代を残します。途中ファイルや旧移行時のバックアップは対象外です。
- PCは電源が入り、対象ユーザーがサインインしている必要があります。スリープ・オフラインの間はVPS側だけに保存され、次にタスクが動くと残っている世代を取得します。
- VPSには暗号化用の公開証明書のみを配置します。取得用SSH鍵は、暗号化済みアーカイブの`list`と`fetch`だけを実行できます。バックアップと鍵をGit、OneDrive、公開バケットへ置かないでください。

## 確認と復元テスト

VPSの実行結果は`journalctl -u queuequest-db-backup.service`で、PCの最終取得結果は`%LOCALAPPDATA%\QueueQuestBackup\last-pull.txt`とタスクスケジューラで確認できます。失敗内容は`last-error.txt`にも記録されます。

タスクを待たず実行する場合はVPSで`systemctl start queuequest-db-backup.service`、PCで`Start-ScheduledTask -TaskName QueueQuestBackupPull`を使います。

PCの取得スクリプトを更新するときは、`pull.ps1`と`retention.ps1`の両方を`%LOCALAPPDATA%\QueueQuestBackup`へ配置してください。

PCのPowerShell 7から作業ツリーで`./ops/queuequest-backup/restore-test.ps1`を実行すると、最新のPCコピーをメモリ上で復号し、VPSのネットワークなし・一時ディスクのPostgreSQLへ復元します。`-Archive`で世代を選べます。本番DBを復元先にするモードはありません。元のダンプと同一スナップショットの全テーブルの行数・内容指紋が一致すると`QUEUEQUEST_RESTORE_OK`を出し、一時コンテナを削除します。

復号には`%LOCALAPPDATA%\QueueQuestBackup\keys`の暗号化済み秘密鍵とパスフレーズが必要です。パスフレーズのDPAPIコピーは現在のWindowsユーザー用です。PC紛失・初期化時にも復元できるよう、暗号化済み秘密鍵とパスフレーズを別々の安全な場所に保管してください。VPSに置いた公開証明書では復号できません。
