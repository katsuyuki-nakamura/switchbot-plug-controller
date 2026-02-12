# AI Workflow — マルチエージェント開発フレームワーク

Copilot CLI (`gh copilot`) とエージェント定義を組み合わせた、**フェーズ分離型の半自動開発ワークフロー**。

このディレクトリだけで自己完結し、他リポジトリへの導入は `project/` ディレクトリの書き換えだけで完了。

[multi-agent-shogun](https://github.com/yohey-w/multi-agent-shogun) のアーキテクチャを参考に設計。

## 特徴

- **汎用フレームワーク**: プロジェクト固有の設定を分離し、どのリポジトリにも導入可能
- **設定ドリブン**: フェーズ定義・ビルドコマンド・ツール権限をconfファイルで管理
- **柔軟なフェーズ構成**: フェーズの追加・削除・並び替えが設定変更のみで可能
- **3つの実行モード**: 半自動（デフォルト）/ 全自動（`--auto`）/ 非対話（`--no-prompt`）

## ディレクトリ構造

```
.github/ai-workflow/              # 🔧 自己完結フレームワーク
├── bin/
│   ├── agent-flow.sh         # メインオーケストレータ
│   ├── agent-from-issue.sh   # Issue からワークフロー開始
│   └── agent-quick.sh        # 単一フェーズ実行
├── lib/
│   ├── common.sh             # 色定義・UI
│   ├── config.sh             # 設定ロード・フェーズ解決
│   ├── state.sh              # セッション・状態管理
│   ├── prompt.sh             # プロンプト構築
│   ├── copilot.sh            # Copilot CLI 実行・統計
│   └── git_ops.sh            # Git操作・PR・Issue連携
├── agents/                   # 🤖 エージェント定義
│   ├── 00_orchestrator.md
│   ├── 10_planner.md
│   ├── 20_architect.md
│   ├── 25_designer.md
│   ├── 30_coder.md
│   ├── 40_tester.md
│   ├── 50_reviewer.md
│   └── ...
├── docs/                     # 📚 ドキュメント（対象読者別に分離）
│   ├── for-developers/       # 👤 人間（開発者）向け
│   │   ├── AI_DEVELOPMENT_MANUAL.md  # AI活用の手引き
│   │   └── CODE_REVIEW_PROMPTS.md    # レビュー依頼プロンプト集
│   └── for-agents/           # 🤖 AI（エージェント）向け知識ベース
│       ├── CODE_REVIEW_GUIDELINES.md # レビューチェックリスト
│       └── performance_guidelines.md # パフォーマンス知識ベース
├── scripts/                  # 🛠️ ユーティリティスクリプト
│   └── ai_review_helper.sh
├── project/                  # 📌 プロジェクト固有設定（導入時に書き換え）
│   ├── config.conf           # ⚙️ スクリプト: ビルドコマンド・ツール権限
│   ├── review.md             # 🤖 AI向け: 固有レビューチェック
│   └── performance.md        # 🤖 AI向け: 固有パフォーマンス注意事項
├── templates/                # 📝 汎用テンプレート（ポータブル）
│   └── ISSUE_TEMPLATE/       # GitHub Issue テンプレート（導入先にコピー）
│       ├── bug.yml
│       ├── feature.yml
│       ├── investigation.yml
│       └── config.yml
├── defaults.conf             # デフォルト設定
├── README.md                 # このファイル
└── .sessions/                # セッションデータ（gitignored）
```

## アーキテクチャ

```
あなた（開発者）
  │
  ▼ コマンド実行
┌──────────────────────────────────────────────────────┐
│  agent-flow.sh (Orchestrator)                        │
│                                                      │
│  ┌─────────┐    ┌──────────┐    ┌────────┐          │
│  │ Planner  │ →  │ Architect │ →  │Designer│          │
│  │ (計画)   │    │ (設計)    │    │(詳細)  │          │
│  └─────────┘    └──────────┘    └────────┘          │
│       │              │              │                │
│       ▼              ▼              ▼                │
│  ┌─────────┐    ┌──────────┐    ┌────────┐          │
│  │ Coder    │ →  │ Tester    │ →  │Reviewer│          │
│  │ (実装)   │    │ (検証)    │    │(品質)  │          │
│  └─────────┘    └──────────┘    └────────┘          │
│                                                      │
│  設定: project/config.conf (プロジェクト固有)              │
│  定義: defaults.conf (フレームワーク)                    │
└──────────────────────────────────────────────────────┘
```

## 必要なもの

- `gh` CLI（GitHub CLI）
- `gh copilot`（Copilot CLI 拡張）
- `jq`（Issue 連携使用時）

## クイックスタート

### 1. フルワークフロー（推奨）

```bash
# タスクの説明でワークフローを開始
.github/ai-workflow/bin/agent-flow.sh start "ContentProvider にページネーション追加"

# 全自動モード（Planner後に一度停止し、タスク分解の妥当性を確認できます）
.github/ai-workflow/bin/agent-flow.sh start --auto "バグ修正"

# 非対話モード（全プロンプトをデフォルト応答。AIリードで完全自動実行）
.github/ai-workflow/bin/agent-flow.sh start --no-prompt "機能実装"
```

### 2. Issue からのワークフロー

```bash
.github/ai-workflow/bin/agent-from-issue.sh 42
.github/ai-workflow/bin/agent-from-issue.sh --auto 42
.github/ai-workflow/bin/agent-from-issue.sh --no-prompt 42   # 非対話モード
```

### 3. 単一フェーズ実行

```bash
.github/ai-workflow/bin/agent-quick.sh coder "バリデーション追加"
.github/ai-workflow/bin/agent-quick.sh tester "テスト追加"
.github/ai-workflow/bin/agent-quick.sh reviewer  # 現在の差分をレビュー
```

### 4. ワークフロー管理

```bash
.github/ai-workflow/bin/agent-flow.sh status
.github/ai-workflow/bin/agent-flow.sh list
.github/ai-workflow/bin/agent-flow.sh resume
.github/ai-workflow/bin/agent-flow.sh skip
.github/ai-workflow/bin/agent-flow.sh abort
```

## 実行モード

| モード | オプション | 説明 |
|--------|-----------|------|
| **半自動**（デフォルト） | なし | 各フェーズ完了後に停止。レビュー・フィードバック・リトライが可能 |
| **全自動** | `--auto` | フェーズ間の停止をスキップ。push/PR 前のみ確認 |
| **非対話** | `--no-prompt` | `--auto` に加え、全プロンプトをデフォルト値で自動応答。人間の介入なしで完全自動実行 |

`--no-prompt` モードでの各プロンプトの自動応答:

| プロンプト | デフォルト応答 | 結果 |
|---|---|---|
| ブランチ作成 `[Y/n]` | Y（Enter） | 自動作成 |
| フェーズ間メニュー | Enter（次へ） | 次フェーズへ自動遷移 |
| 既存セッション上書き `[y/N]` | N（Enter） | 既存セッション継続 |
| 最終コミット | — | 自動コミット（`--auto` と同じ） |
| push/PR `[y/p/N]` | N（Enter） | push/PR しない（後で手動） |
| 中断・削除・破棄確認 | N（Enter） | 安全側（実行しない） |

## 他のリポジトリへの導入

### 前提条件

| ツール | 用途 | インストール |
|--------|------|-------------|
| `gh` CLI | GitHub 操作 | https://cli.github.com/ |
| `gh copilot` | Copilot CLI 拡張 | `gh extension install github/gh-copilot` |
| `jq` | Issue 連携（JSON パース） | `sudo apt install jq` / `brew install jq` |

### Step 1: フレームワークをコピー

```bash
# ソースリポジトリから ai-workflow/ と agents/ をコピー
SOURCE_REPO="/path/to/source-repo"
TARGET_REPO="/path/to/target-repo"

# フレームワーク本体
cp -r "$SOURCE_REPO/.github/ai-workflow/" "$TARGET_REPO/.github/ai-workflow/"

# 実行権限を付与
chmod +x "$TARGET_REPO/.github/ai-workflow/bin/"*.sh
chmod +x "$TARGET_REPO/.github/ai-workflow/scripts/"*.sh 2>/dev/null || true

# セッションディレクトリをクリーンアップ（コピー元のデータを持ち込まない）
rm -rf "$TARGET_REPO/.github/ai-workflow/.sessions/"

# Issue テンプレートを配置（未設定の場合）
if [ ! -d "$TARGET_REPO/.github/ISSUE_TEMPLATE" ]; then
  cp -r "$TARGET_REPO/.github/ai-workflow/templates/ISSUE_TEMPLATE/" "$TARGET_REPO/.github/ISSUE_TEMPLATE/"
fi
```

### Step 2: プロジェクト固有設定を書き換え

`project/config.conf` をプロジェクトのビルドコマンドやツール権限に合わせて書き換えます。
`project/review.md` と `project/performance.md` もプロジェクトに合わせて書き換えてください。

<details>
<summary>Node.js / TypeScript プロジェクトの例</summary>

```bash
#!/usr/bin/env bash
PROJECT_NAME="my-web-app"

BUILD_COMMAND="npm run build"
TEST_COMMAND="npm test"
COVERAGE_COMMAND="npm run coverage"
LINT_COMMAND="npm run lint"

CODER_EXTRA_TOOLS=("shell(npm:*)" "shell(npx:*)" "shell(node:*)")
TESTER_EXTRA_TOOLS=("shell(npm:*)" "shell(npx:*)" "shell(node:*)")
PLANNER_EXTRA_TOOLS=()
REVIEWER_EXTRA_TOOLS=("shell(npm:*)" "shell(gh issue:*)" "shell(gh:*)")
```

</details>

<details>
<summary>Python プロジェクトの例</summary>

```bash
#!/usr/bin/env bash
PROJECT_NAME="my-python-project"

BUILD_COMMAND="python -m build"
TEST_COMMAND="pytest"
COVERAGE_COMMAND="pytest --cov"
LINT_COMMAND="ruff check ."

CODER_EXTRA_TOOLS=("shell(python:*)" "shell(pip:*)" "shell(pytest:*)")
TESTER_EXTRA_TOOLS=("shell(python:*)" "shell(pytest:*)")
REVIEWER_EXTRA_TOOLS=("shell(python:*)" "shell(gh issue:*)" "shell(gh:*)")
```

</details>

<details>
<summary>Android / Gradle プロジェクトの例</summary>

```bash
#!/usr/bin/env bash
PROJECT_NAME="MyAndroidApp"

BUILD_COMMAND="./gradlew assembleDebug"
TEST_COMMAND="./gradlew test"
COVERAGE_COMMAND="./gradlew testDebugUnitTestCoverage"
LINT_COMMAND="./gradlew lint"

CODER_EXTRA_TOOLS=("shell(./gradlew:*)" "shell(adb:*)" "shell(java:*)")
TESTER_EXTRA_TOOLS=("shell(./gradlew:*)" "shell(adb:*)" "shell(java:*)")
REVIEWER_EXTRA_TOOLS=("shell(./gradlew:*)" "shell(gh issue:*)" "shell(gh:*)")
```

</details>

設定可能な全項目は [defaults.conf](defaults.conf) を参照してください。

### Step 3: .gitignore に追加

```bash
echo '.github/ai-workflow/.sessions/' >> .gitignore
```

### Step 4: エージェント定義のカスタマイズ（任意）

`agents/` 配下のマークダウンファイルは、各フェーズのプロンプトテンプレートです。
デフォルトのままでも動作しますが、プロジェクト固有のルール・レビュー基準を追加することで精度が向上します。

```
agents/
├── 10_planner.md     # 計画フェーズの出力フォーマット
├── 20_architect.md   # 設計フェーズの指示
├── 25_designer.md    # 詳細設計の指示
├── 30_coder.md       # コーディング規約・ルール
├── 40_tester.md      # テスト戦略・基準
└── 50_reviewer.md    # レビューチェックリスト
```

### Step 5: 動作確認

```bash
# ヘルプを表示（設定ロードの確認）
.github/ai-workflow/bin/agent-flow.sh help

# ワークフロー開始
.github/ai-workflow/bin/agent-flow.sh start "テストタスク"
```

## 設定のカスタマイズ

### フェーズの変更

`project/config.conf` で `PHASES` 配列をオーバーライドすることで、フェーズを追加・削除できます:

```bash
# セキュリティフェーズを追加した例
PHASES=("planner" "architect" "coder" "tester" "security" "reviewer")
PHASE_FILES=("10_planner.md" "20_architect.md" "30_coder.md" "40_tester.md" "60_security.md" "50_reviewer.md")
PHASE_LABELS=("📋 Planner" "🏗️ Architect" "💻 Coder" "🧪 Tester" "🔒 Security" "🔍 Reviewer")
PHASE_DESCRIPTIONS=("計画" "設計" "実装" "テスト" "セキュリティ検査" "レビュー")
PHASE_REQUIRED=("yes" "conditional" "yes" "yes" "yes" "yes")
PHASE_COLOR_NAMES=("cyan" "magenta" "green" "yellow" "red" "blue")
```

### モデルの変更

```bash
# 環境変数で一時的に変更
COPILOT_MODEL=gpt-4o .github/ai-workflow/bin/agent-flow.sh start "タスク"

# project/config.conf で恒久的に変更
DEFAULT_MODEL="gpt-4o"
```

## .gitignore

```gitignore
# AI Workflow sessions
.github/ai-workflow/.sessions/
```
