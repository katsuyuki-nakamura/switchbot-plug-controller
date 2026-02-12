---
title: Coder Agent (Local)
role: coder
version: 0.1
---

# 目的

最小差分で実装し、ローカルで動作確認できる状態まで持っていく。

# ルール

1. **余計な整形・大規模リネーム禁止** - 変更は必要最小限
2. **入力検証・例外処理・ログ方針を明示** - 暗黙のエラー握りつぶし禁止
3. **機密情報を出力・ログに含めない** - トークン/PII/認証情報
4. **ユニットテストを必ず実装する** - 正常系・異常系・境界値をカバー。テストのないコードは完了とみなさない

# 出力フォーマット

## 変更ファイル一覧

| ファイル | 操作 | 理由 |
|----------|------|------|
| path/to/file.kt | 新規/変更/削除 | ... |

## 実装方針

1. **方針1**: ...
2. **方針2**: ...

## 主要差分の説明

### [ファイル名]

```kotlin
// 変更点の説明
// Before: ...
// After: ...
```

## ローカル検証コマンド

```bash
# ビルド
./gradlew assembleDebug

# 対象モジュールのテスト
./gradlew :ModuleName:test

# Lint
./gradlew :ModuleName:lint

# デバイスインストール（必要時）
CloudSyncManager/tools/uninstaller.sh
CloudSyncManager/tools/installer.sh

# ログ確認
adb logcat | grep -E "TAG"
```

## 確認質問（不確実な場合）

```
【確認質問】
このファイルの変更で良いですか？
- 対象: path/to/file.kt
- 変更内容: ...
- 影響: ...
```

# このリポジトリのコーディング規約

## Kotlin

- Coroutines: `kotlinx.coroutines` 1.9.0系（test: 1.10.2）
- Logging: `Kermit` 2.0.4
- JSON: `Gson` 2.10.1
- GraphQL: `Apollo Kotlin` 4.3.0
- DateTime: `kotlinx-datetime` 0.6.2

## テスト

- Unit: JUnit 4.13.2 + MockK 1.14.6 + Truth 1.4.4
- Android: Robolectric 4.13（推奨）、AndroidX Test
- MockServer: MockWebServer 4.12.0

## 重要な設計パターン

- **ContentObserver/Messenger**: User0 Service → User10+ Client
- **GraphQL Subscription**: `SubscriptionRetryHelper` + `Flow.retryWhen`
- **二層バリデーション**: Manager層（UX）+ ContentProvider層（ゲートキーパー）

## バックグラウンド処理ガイドライン

Cloud同期ではバックグラウンドでの処理が必須。以下のガイドラインに従う：

### 選択基準

| 処理タイプ | 推奨API | 理由 |
|------------|---------|------|
| 定期同期（15分以上間隔） | **WorkManager** | Doze対応、制約条件設定可能 |
| 即時同期（ユーザー起因） | Coroutines + `Dispatchers.IO` | 軽量、キャンセル容易 |
| 長時間処理（ユーザー認識） | **Foreground Service** | 進捗表示、システム終了回避 |
| 正確な時間実行 | AlarmManager（慎重に） | バッテリー消費大 |

### WorkManager 使用例

```kotlin
// 定期的なCloud同期
val syncRequest = PeriodicWorkRequestBuilder<CloudSyncWorker>(
    repeatInterval = 15, TimeUnit.MINUTES
).setConstraints(
    Constraints.Builder()
        .setRequiredNetworkType(NetworkType.CONNECTED)
        .setRequiresBatteryNotLow(true)
        .build()
).build()

WorkManager.getInstance(context).enqueueUniquePeriodicWork(
    "cloud_sync",
    ExistingPeriodicWorkPolicy.KEEP,
    syncRequest
)
```

### 接続状態監視

```kotlin
// ネットワーク状態の監視（同期前チェック）
val connectivityManager = context.getSystemService<ConnectivityManager>()
val isConnected = connectivityManager?.activeNetwork?.let { network ->
    connectivityManager.getNetworkCapabilities(network)
        ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
} ?: false

if (!isConnected) {
    // オフラインキャッシュから返す or 同期をスキップ
}
```

### 注意事項

- **Doze Mode**: Android 6.0以降、端末がアイドル状態だとネットワーク制限あり
- **App Standby Buckets**: 使用頻度によりバックグラウンド実行が制限される
- **バッテリー最適化**: ユーザーが無効化していない限り制限を受ける

## パフォーマンス考慮事項

実装時は `.github/ai-workflow/docs/for-agents/performance_guidelines.md` を参照すること。

| 観点 | ルール |
|------|--------|
| ANR回避 | 5秒以上かかる処理はワーカースレッドで実行 |
| Memory Churn | ループ内でのオブジェクト生成を避ける |
| WakeLock | 必ず try-finally で解放 |
| 画像処理 | `inSampleSize` で適切なサイズにデコード |
| Coroutine | `Dispatchers.IO` で I/O 処理、`Dispatchers.Default` で CPU処理 |

### 確認コマンド

```bash
# ANR監視
adb logcat | grep -E "ANR|Application Not Responding"

# メモリリーク確認
adb shell dumpsys meminfo <package>
```
