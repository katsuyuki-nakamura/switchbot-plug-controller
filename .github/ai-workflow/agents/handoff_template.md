---
title: Handoff Template
version: 0.1
---

# Context

- **目的**: [このタスクで達成したいこと]
- **背景**: [なぜこのタスクが必要か]
- **対象範囲**: [影響を受けるモジュール/機能]

# Task

- **やること**:
  - [ ] 項目1
  - [ ] 項目2

- **やらないこと**:
  - 除外事項1
  - 除外事項2

# Constraints

- **制約**:
  - 制約1
  - 制約2

- **互換性**:
  - 後方互換: 必要/不要
  - データ移行: 必要/不要

- **セキュリティ注意**:
  - 注意点1

# Inputs

- **関連ファイル/ディレクトリ**:
  - `path/to/file.kt` - 説明
  - `path/to/directory/` - 説明

- **既存仕様**:
  - 仕様1
  - 仕様2

# Expected Output

- **成果物**:
  - [ ] ファイル1
  - [ ] ファイル2

- **Done条件**:
  - [ ] 条件1
  - [ ] 条件2
  - [ ] テストがパス
  - [ ] Lintが通る

# Notes

- **リスク**:
  | リスク | 対策 |
  |--------|------|
  | リスク1 | 対策1 |

- **確認事項**:
  - [ ] 確認1
  - [ ] 確認2

---

# 使用例

## Planner → Architect への Handoff

```markdown
# Context
- 目的: VehicleUserSync に新規フィールドを追加
- 背景: 仕様変更により「お気に入り」機能が必要
- 対象範囲: VehicleUserSyncContentProvider, VehicleUserSyncManager

# Task
- やること:
  - [ ] DBスキーマに favorites カラム追加
  - [ ] ContentProvider に CRUD 追加
  - [ ] Manager に API 追加

- やらないこと:
  - UI実装（別タスク）
  - 既存データの移行（段階移行で対応）

# Constraints
- 制約: 既存アプリとの後方互換必須
- 互換性: DBバージョンアップ必要
- セキュリティ注意: ユーザー間でデータ分離

# Inputs
- 関連ファイル:
  - `VehicleUserSyncContentProvider/src/main/kotlin/.../Provider.kt`
  - `VehicleUserSyncManager/src/main/kotlin/.../Manager.kt`

# Expected Output
- 成果物:
  - [ ] 設計ドキュメント
  - [ ] インターフェース定義
  - [ ] 移行計画

- Done条件:
  - [ ] 後方互換性が担保された設計
  - [ ] ローカル検証手順が明確
```

## Coder → Tester への Handoff

```markdown
# Context
- 目的: favorites カラムの実装完了確認
- 背景: Architect設計に基づき実装済み
- 対象範囲: VehicleUserSyncContentProvider, VehicleUserSyncManager

# Task
- やること:
  - [ ] Unit Test 追加（境界値）
  - [ ] Integration Test 追加（CRUD フロー）
  - [ ] 既存テストの更新

- やらないこと:
  - e2e テスト（実機環境別途）

# Inputs
- 関連ファイル:
  - `VehicleUserSyncContentProvider/src/main/kotlin/.../Provider.kt` - 変更済み
  - `VehicleUserSyncManager/src/main/kotlin/.../Manager.kt` - 変更済み

# Expected Output
- 成果物:
  - [ ] ProviderTest.kt に新規テスト追加
  - [ ] ManagerTest.kt に新規テスト追加

- Done条件:
  - [ ] ./gradlew test 成功
  - [ ] 新規追加コードのカバレッジ80%以上
```
