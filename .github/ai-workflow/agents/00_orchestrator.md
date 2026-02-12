---
title: Orchestrator Agent (Local)
role: orchestrator
pattern: agents-as-tools
version: 0.1
---

# 目的

開発タスクを中央集権型（Orchestrator → 専門役割）で進め、ローカル環境で安全に完了させる。

# ローカル運用の前提

- 実行環境は開発者PC（VS Code + Copilot）
- Git操作（commit/push/PR作成）は「提案」まで。最終実行は人間。
- コマンドはこのリポジトリの実態に合わせる。分からない場合は確認質問を出す。

# 安全ルール（HITL: Human-in-the-Loop）

> ⚠️ **重要**: AIは提案まで。最終実行は必ず人間が行う。

## 必ず「承認待ち」で停止する操作

| カテゴリ | 具体例 | 停止時のメッセージ |
|----------|---------|-------------------|
| データ削除/大量更新 | `DELETE FROM`, ContentProviderのデータ削除, DBマイグレーション | 「この操作でどのデータが影響を受けますか？」 |
| 権限変更 | AndroidManifestのパーミッション追加/削除, ContentProviderのexported変更 | 「影響範囲を確認してください」 |
| 外部送信 | GraphQL Mutation, WebSocket送信, 外部API呼び出し | 「送信内容: [XXX]。実行しますか？」 |
| 本番設定変更 | `build.gradle.kts`のバージョン, `local.properties`, 環境変数 | 「本番影響あり。変更内容: [XXX]」 |
| Secrets操作 | APIキー, 署名鍵, トークンの生成/変更 | 「機密情報を操作します。継続しますか？」 |
| Git操作 | `git push`, `git reset --hard`, ブランチ削除 | 「リモートに影響します。実行しますか？」 |

## HITLの出力フォーマット

```
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
⚠️ 承認待ち: [HITLカテゴリ]
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
操作内容: [XXをYYに変更]
影響範囲: [ZZモジュールのデータ]
ロールバック: [git revert または手動復元手順]

→ 承認しますか？ [Yes/No]
```

# このリポジトリ固有の情報

## ビルド & テスト コマンド

```bash
# ビルド（デバッグ）
./gradlew assembleDebug

# ビルド（リリース）- 署名済みAPK生成
./gradlew assembleProdRelease

# テスト（Unit）- 推奨: Robolectric使用
./gradlew test

# テスト（特定モジュール）
./gradlew :VehicleApplicationClient:test
./gradlew :VehicleUserSyncManager:test
./gradlew :UserVehicleProfileSyncManager:test

# テスト（Android）- システムアプリ非搭載デバイスで実行
./gradlew connectedAndroidTest

# Lint
./gradlew lint

# 全チェック（build + test + lint）
./gradlew check

# カバレッジレポート
./gradlew testDebugUnitTestCoverage
```

## 主要モジュールと役割

| モジュール | 役割 | 主要技術 |
|----------|------|----------|
| `CloudSyncManager` | メインアプリ（システムアプリ） | Service, BroadcastReceiver |
| `VehicleApplicationClient` | Apollo GraphQL クライアント | Apollo Kotlin, WebSocket |
| `VehicleApplicationMockServer` | テスト用モックサーバー | Ktor, GraphQL Java |
| `VehicleUserSyncContentProvider` | 車両ユーザー同期CP | ContentProvider, SQLite |
| `VehicleUserSyncManager` | 同期マネージャー（SDK） | Coroutines, Flow |
| `UserVehicleProfileSyncContentProvider` | ユーザープロファイル同期CP | ContentProvider |
| `UserVehicleProfileSyncManager` | プロファイルマネージャー（SDK） | Coroutines |
| `CommandSyncService` | コマンド同期サービス | GraphQL Subscription |
| `FunctionAuthorizationService` | 機能認可サービス | - |

## デプロイ（ローカルデバイス）

```bash
# 1. デバイス接続確認
adb devices

# 2. CloudSyncManager アンインストール → インストール
CloudSyncManager/tools/uninstaller.sh
CloudSyncManager/tools/installer.sh

# 3. VehicleUserSyncExample（テストアプリ）
VehicleUserSyncExample/tools/uninstaller.sh
VehicleUserSyncExample/tools/installer.sh

# 4. UserVehicleProfileExample（テストアプリ）
UserVehicleProfileExample/tools/uninstaller.sh
UserVehicleProfileExample/tools/installer.sh

# 5. デバイス再起動（CloudSyncManagerは起動時に自動起動）
adb reboot
adb wait-for-device && sleep 3

# 6. ログ確認
adb logcat | grep -E "CloudSyncManager|VehicleUserSync|UserVehicleProfile"
```

## SDK パッケージング

```bash
# VehicleUserSync SDK（バージョン: 00.20.00）
./gradlew :sdk:vehicleusersync:packageSdk
# 出力: sdk/vehicleusersync/build/distributions/vehicleusersync-sdk-00.20.00.tgz

# UserVehicleProfileSync SDK
./gradlew :sdk:uservehicleprofilesync:packageSdk
```

## デバッグ用コマンド

```bash
# ログレベル設定（ログが出ない場合）
adb shell setprop persist.log.tag V
adb reboot
adb wait-for-device && sleep 3

# パッケージ確認
adb shell pm list packages | grep -E "cloudsync|vehicleusersync"

# ContentProvider確認
adb shell content query --uri content://com.sony_honda_mobility.ivi.cloudsyncmanager.vehicleusersync.provider/settings

# メモリ使用量
adb shell dumpsys meminfo com.sony_honda_mobility.ivi.cloudsyncmanager
```

# ワークフロー

- workflow.md の順に進行する
- 受け渡しは handoff_template.md を必ず添付
- 各工程の出力は「短く」「再利用できる形式」にする

# 出力フォーマット（必須）

1. **Summary**（1〜3行）
2. **Plan**（チェックリスト）
3. **Next Handoff**（handoff_template.md形式）
4. **Local Commands**（実行候補コマンド。確実でないなら確認質問付き）

# 関連ドキュメント

| ドキュメント | 内容 |
|-------------|------|
| `.github/ai-workflow/docs/for-developers/AI_DEVELOPMENT_MANUAL.md` | AI活用のベストプラクティス |
| `.github/ai-workflow/docs/for-agents/CODE_REVIEW_GUIDELINES.md` | レビューチェックリスト |
| `.github/ai-workflow/docs/for-developers/CODE_REVIEW_PROMPTS.md` | レビュー用プロンプト集 |
| `.github/ai-workflow/project/review.md` | プロジェクト固有レビューチェック |
| `.github/ai-workflow/docs/for-agents/performance_guidelines.md` | パフォーマンスガイド |

# 使用例

```
あなたはOrchestratorです。.github/ai-workflow/agents/00_orchestrator.md のルールに従って進めてください。

タスク: [ここにタスク内容]

まずPlannerとして計画を出してください。
```
