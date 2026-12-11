# QueueQuest 障害通知

通知先はQueueQuest専用Discord Webhookです。公開サイトを止めず、ランキング・データベース・他のCoolifyプロジェクトの設定を変更しません。

- **外部監視:** GitHub Actionsが約10分ごとに本番の`/health`を取得します。1回の監視で3回とも失敗した場合を障害とし、障害になったときと復旧したときだけ通知します。前回通知に失敗した実行を通知済みにはしません。
- **VPS監視:** `queuequest-monitor.timer`が約5分ごとに、VPSルートディスク（85%以上で障害、80%未満で復旧）、QueueQuestのDBバックアップ（タイマー、ジョブの失敗、36時間以内の世代の有無）、VPSの自動デプロイ（タイマー、ジョブ、ロールバック等の失敗マーカー）を確認します。
- **CI通知:** 本番`main`のアカウント・対戦テストまたはR2公開が失敗・タイムアウトした場合は、該当するGitHub Actionsの実行リンクを通知します。

## 運用

- VPS: `systemctl list-timers queuequest-monitor.timer`、`journalctl -u queuequest-monitor.service`。チェックのみは `python3 /opt/queuequest-monitor/vps.py --check`、明示テスト通知は `python3 /opt/queuequest-monitor/vps.py --test`。
- GitHub: **QueueQuest external alerts** の手動実行で `test_notification` を有効にすると、障害と区別されたテスト通知が届きます。`QQ_MONITOR_ENABLED` を `false` にすると外部通知を停止できます。
- GitHubの定時ジョブは遅れることがあり、公開リポジトリで60日間アクティビティがない場合は自動で無効になります。GitHub Actions画面で状態を確認してください。
- Webhookを更新した場合は、VPSの `/etc/queuequest-monitor/discord.url`（rootのみ読める）とGitHub Actions Secret `QQ_DISCORD_WEBHOOK` を一緒に更新します。WebhookをGit・コマンドライン引数・チャットに書かないでください。VPSの監視スクリプトは`/opt/queuequest-monitor`へSSHで配置します。
- PCが停止している間にも通知できるように、今回のバックアップ監視はVPS上のバックアップを対象にします。Windows側のコピー確認は[バックアップ手順](../queuequest-backup/README.md)を参照してください。
