---
title: Local Multi-Agent Workflow (Agents-as-Tools)
version: 0.2
---

# 標準フロー

```plantuml
@startuml
skinparam ActivityBackgroundColor #f0f0f0
skinparam ActivityBorderColor #333333

start

:**1. Planner**|
ゴール定義・タスク分解・Done条件;
note right: 必須

if (仕様が曖昧?) then (Yes)
  :確認質問;
  ->回答待ち;
else (No)
endif

if (モジュール構造変更?) then (Yes)
  :**2. Architect**|
  モジュール構造・責務分担・データフロー設計;
  note right: 条件付き
else (No)
endif

if (API/型/IF変更?) then (Yes)
  :**3. Designer**|
  API・型・IF・シーケンスの詳細設計;
  note right: 条件付き
else (No)
endif

:**4. Coder**|
実装・ユニットテスト実装・ローカル検証;
note right: 必須

if (ビルド・テスト成功?) then (Yes)
else (No)
  :Coderに戻る;
  -[dashed]->
endif

:**5. Tester**|
テスト検証・カバレッジ確認・品質レビュー;
note right: 必須

if (カバレッジ不足/テスト品質問題?) then (Yes)
  :Coderに差し戻し|
  テスト追加指示;
  -[dashed]->
else (No)
endif

:**6. Reviewer**|
5層レビュー（セキュリティ・品質・パフォーマンス・保守性・HITL）;
note right: 必須

if (レビューブロック?) then (Yes)
  :Coderに戻る;
  -[dashed]->
else (No)
endif

if (HITL条件?) then (Yes)
  #ffcccc:⚠️ 承認待ち;
  if (承認?) then (Yes)
  else (却下)
    :CoderまたはArchitectに戻る;
    -[dashed]->
  endif
endif

#ccffcc:✅ 完了;

stop
@enduml
```

## フロー詳細

| 順序 | Agent | 必須/条件付き | 出力 | 次工程への入力 |
|------|-------|--------------|------|----------------|
| 1 | Planner | 必須 | タスク分解、Done条件、後続フェーズ要否 | 作業スコープ |
| 2 | Architect | 構造変更時 | 設計方針、影響範囲、代替案、リスク | 設計ガイド |
| 3 | Designer | API/IF変更時 | API定義、型、シーケンス図、実装手順 | 実装仕様 |
| 4 | Coder | 必須 | 実装、ユニットテスト、変更ファイル一覧 | テスト検証対象 |
| 5 | Tester | 必須 | テスト実行結果、カバレッジ、差し戻し指示 | 検証済み変更 |
| 6 | Reviewer | 必須 | 判定、指摘一覧、HITL承認依頼 | レビュー済み変更 |

# ルーティング規則

## いつどのAgentを呼ぶか

| 状況 | 対応 |
|------|------|
| 仕様が曖昧 | Plannerで確認質問 → 確定後に進む |
| モジュール構造変更・新規モジュール | **Architect必須** |
| API/型/IF の追加・変更 | **Designer必須** |
| 大規模機能追加 | **Architect + Designer 両方必須** |
| バグ修正・テスト追加 | Planner → Coder → Tester → Reviewer（設計フェーズ不要） |
| 重要フロー変更 | Testerでe2e優先 |

## HITL（Human-in-the-Loop）条件

以下に該当する場合、**Reviewer が承認待ちで停止**：

| カテゴリ | 具体例 | リスク | ロールバック方法 |
|----------|---------|------|----------------|
| データ削除/大量更新 | `DELETE FROM`, DBマイグレーション | データ損失 | バックアップから復元 |
| 権限変更 | パーミッション追加/削除, `exported="true"` | セキュリティホール | git revert |
| 外部送信 | GraphQL Mutation, WebSocket送信 | 想定外のデータ送信 | サーバー側でロールバック |
| 本番設定変更 | バージョン, 署名設定, 環境変数 | リリース影響 | git revert |
| Secrets操作 | APIキー生成/変更, トークン更新 | 認証情報漏洩 | キーローテーション |
| Git操作 | `push`, `reset --hard`, ブランチ削除 | 履歴損失 | reflogから復元 |

# 成果物の受け渡し

## 原則

1. **handoff_template.md を必ず添付**
2. 各工程のアウトプットは次工程がそのまま使える粒度にする
3. 曖昧な情報は「仮」と明記し、確認質問を付ける

## Handoffの流れ

```
Planner
  ↓ [Handoff: タスク分解、Done条件、フェーズ要否]
Architect（必要時）
  ↓ [Handoff: 設計方針、影響範囲、Designer への申し送り]
Designer（必要時）
  ↓ [Handoff: API定義、型、シーケンス、実装手順]
Coder
  ↓ [Handoff: 変更ファイル、実装内容、テストコード]
Tester
  ↓ [Handoff: テスト実行結果、カバレッジ、差し戻し指示]
Reviewer
  ↓ [Handoff: 判定、指摘、HITL承認依頼]
完了
```

# ローカル実行チェックリスト

各フェーズで以下を確認：

## Coder後

- [ ] `./gradlew assembleDebug` 成功
- [ ] `./gradlew lint` 警告確認

## Tester後

- [ ] `./gradlew test` 成功
- [ ] 新規テストがパス

## Reviewer後

- [ ] 全指摘に対応済み or 理由付きでスキップ
- [ ] HITL条件に該当する場合は承認取得

# エラー時の対応

| エラー | 対応 |
|--------|------|
| ビルド失敗 | Coderに戻って修正 |
| テスト失敗 | 実装が正しいかテストが正しいか判断 → 修正 |
| レビューブロック | 指摘に対応 → 再レビュー |
| HITL承認必要 | 承認取得 or 設計見直し |

# コマンドまとめ

## ビルド & テスト

```bash
# ビルド（デバッグ）
./gradlew assembleDebug

# テスト（全モジュール）
./gradlew test

# テスト（特定モジュール）
./gradlew :VehicleApplicationClient:test

# テスト（特定クラス）
./gradlew :ModuleName:test --tests "com.package.ClassNameTest"

# カバレッジ
./gradlew testDebugUnitTestCoverage

# Lint
./gradlew lint
```

## デプロイ

```bash
CloudSyncManager/tools/uninstaller.sh
CloudSyncManager/tools/installer.sh

adb reboot && adb wait-for-device && sleep 3
```

## デバッグ

```bash
adb logcat | grep -E "CloudSyncManager|VehicleUserSync|UserVehicleProfile"

# ログレベル設定
adb shell setprop persist.log.tag V
adb reboot && adb wait-for-device && sleep 3
```
