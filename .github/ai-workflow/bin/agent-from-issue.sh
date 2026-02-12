#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# agent-from-issue.sh — GitHub Issue からワークフローを自動開始
# ═══════════════════════════════════════════════════════════════════
# Usage:
#   .github/ai-workflow/bin/agent-from-issue.sh <issue_number>
#   .github/ai-workflow/bin/agent-from-issue.sh --auto <issue_number>
#
# Issue のタイトルと本文を取得し、agent-flow.sh start に渡す
# ═══════════════════════════════════════════════════════════════════

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAMEWORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ライブラリ読み込み（common + config のみ使用）
source "$FRAMEWORK_DIR/lib/common.sh"
source "$FRAMEWORK_DIR/lib/config.sh"

# ─── 引数チェック ──────────────────────────────────────────────────

AUTO_FLAG=""
NO_PROMPT_FLAG=""
ISSUE_NUMBER=""

for arg in "$@"; do
    if [[ "$arg" == "--auto" ]]; then
        AUTO_FLAG="--auto"
    elif [[ "$arg" == "--no-prompt" ]]; then
        NO_PROMPT_FLAG="--no-prompt"
        AUTO_FLAG="--auto"
        NO_PROMPT=true
        export NO_PROMPT
    elif [[ -z "$ISSUE_NUMBER" ]]; then
        ISSUE_NUMBER="$arg"
    fi
done

if [[ -z "$ISSUE_NUMBER" ]]; then
    echo -e "${RED}❌${NC} Issue 番号を指定してください"
    echo "  使い方: $0 [--auto|--no-prompt] <issue_number>"
    echo "  例:     $0 42"
    echo "  全自動: $0 --auto 42"
    echo "  非対話: $0 --no-prompt 42"
    exit 1
fi

# ─── gh CLI チェック ───────────────────────────────────────────────

if ! command -v gh &>/dev/null; then
    echo -e "${RED}❌${NC} gh CLI が見つかりません"
    echo "  インストール: https://cli.github.com/"
    exit 1
fi

# ─── Issue 取得 ────────────────────────────────────────────────────

echo -e "${CYAN}ℹ${NC}  Issue #${ISSUE_NUMBER} を取得中..."

ISSUE_JSON=$(cd "$PROJECT_ROOT" && gh issue view "$ISSUE_NUMBER" --json title,body,labels,assignees,comments 2>/dev/null) || {
    echo -e "${RED}❌${NC} Issue #${ISSUE_NUMBER} が見つかりません"
    exit 1
}

ISSUE_TITLE=$(echo "$ISSUE_JSON" | jq -r '.title')
ISSUE_BODY=$(echo "$ISSUE_JSON" | jq -r '.body // ""')
ISSUE_LABELS=$(echo "$ISSUE_JSON" | jq -r '[.labels[].name] | join(", ")')

# Issue コメントを取得（ワークフロー自動生成コメントを除外）
ISSUE_COMMENTS=$(echo "$ISSUE_JSON" | jq -r '
  [.comments[]
   | select(.body | test("^(📋|🏗|🎨|💻|🧪|👀|✅|❌|🚀|⏳)") | not)
   | select(.body | test("ワークフロー開始|セッション:") | not)
  ] | if length > 0 then
    map("### コメント (" + .author.login + ", " + .createdAt + ")\n\n" + .body)
    | join("\n\n---\n\n")
  else "" end
')

echo ""
echo -e "  ${BOLD}タイトル:${NC} $ISSUE_TITLE"
echo -e "  ${BOLD}ラベル:${NC}   $ISSUE_LABELS"
echo -e "  ${DIM}$(echo "$ISSUE_BODY" | head -5)${NC}"
echo ""

# ─── ブランチ作成提案 ──────────────────────────────────────────────

BRANCH_NAME="feature/issue-${ISSUE_NUMBER}"
CURRENT_BRANCH=$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "main")

echo -e "  ${BOLD}ブランチ:${NC}"
echo -e "    現在: $CURRENT_BRANCH"
echo -e "    提案: $BRANCH_NAME"
echo ""

local answer=""
auto_default_read answer "" "  新しいブランチを作成しますか？ ${BOLD}[Y/n]: ${NC}"
if [[ ! "$answer" =~ ^[Nn] ]]; then
    (cd "$PROJECT_ROOT" && git checkout -b "$BRANCH_NAME" 2>/dev/null) || {
        echo -e "${YELLOW}⚠️${NC}  ブランチが既に存在します。切り替えます..."
        (cd "$PROJECT_ROOT" && git checkout "$BRANCH_NAME" 2>/dev/null) || true
    }
    echo -e "${GREEN}✅${NC} ブランチ: $BRANCH_NAME"
    export WORKFLOW_BRANCH="$BRANCH_NAME"
    if [[ "$CURRENT_BRANCH" == "$BRANCH_NAME" ]]; then
        DEFAULT_BRANCH=$(cd "$PROJECT_ROOT" && git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|refs/remotes/origin/||' || echo "main")
        export ORIGINAL_BRANCH="$DEFAULT_BRANCH"
        echo -e "  ${DIM}PR ベースブランチ: $DEFAULT_BRANCH（現在のブランチと同じため）${NC}"
    else
        export ORIGINAL_BRANCH="$CURRENT_BRANCH"
    fi
fi

# ─── ワークフロー開始 ──────────────────────────────────────────────

TASK_DESCRIPTION="Issue #${ISSUE_NUMBER}: ${ISSUE_TITLE}"

if [[ -n "$ISSUE_BODY" && "$ISSUE_BODY" != "null" ]]; then
    ISSUE_CONTEXT_FILE="$(mktemp /tmp/issue_context_XXXXXX.md)"
    cat > "$ISSUE_CONTEXT_FILE" <<ISSUE_EOF
# Issue #${ISSUE_NUMBER}: ${ISSUE_TITLE}

${ISSUE_BODY}
ISSUE_EOF

    # Issue コメント（ユーザーからの追加指示・補足）を追記
    if [[ -n "$ISSUE_COMMENTS" && "$ISSUE_COMMENTS" != "" ]]; then
        cat >> "$ISSUE_CONTEXT_FILE" <<COMMENTS_EOF

---

## Issue コメント（追加指示・補足）

> ⚠️ 以下のコメントには起票者からの追加指示や方針変更が含まれる場合があります。
> Issue 本文と矛盾する場合は、**コメントの指示を優先**してください。

${ISSUE_COMMENTS}
COMMENTS_EOF
    fi

    export ISSUE_CONTEXT_FILE
fi

echo ""
echo -e "${GREEN}✅${NC} ワークフローを開始します..."
if [[ -n "$NO_PROMPT_FLAG" ]]; then
    echo -e "  ${BOLD}${CYAN}🤖 非対話モード（全プロンプトをデフォルト応答）${NC}"
elif [[ -n "$AUTO_FLAG" ]]; then
    echo -e "  ${BOLD}${CYAN}🚀 全自動モード（push/PR 前に確認あり）${NC}"
fi
echo ""

exec "$SCRIPT_DIR/agent-flow.sh" start $NO_PROMPT_FLAG $AUTO_FLAG "$TASK_DESCRIPTION"
