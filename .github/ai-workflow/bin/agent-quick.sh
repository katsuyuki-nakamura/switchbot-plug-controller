#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# agent-quick.sh — 特定フェーズだけを単発実行
# ═══════════════════════════════════════════════════════════════════
# Usage:
#   .github/ai-workflow/bin/agent-quick.sh <phase> "プロンプト"
#   .github/ai-workflow/bin/agent-quick.sh coder "バリデーション追加"
#   .github/ai-workflow/bin/agent-quick.sh tester "テスト追加"
#   .github/ai-workflow/bin/agent-quick.sh reviewer   # 現在の変更をレビュー
#
# セッション管理なしで、単一フェーズだけを Copilot CLI で実行する
# ═══════════════════════════════════════════════════════════════════

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAMEWORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ライブラリ読み込み
source "$FRAMEWORK_DIR/lib/common.sh"
source "$FRAMEWORK_DIR/lib/config.sh"
source "$FRAMEWORK_DIR/lib/copilot.sh"

# ─── フェーズマッピング（configから動的に構築） ────────────────────
declare -A AGENT_MAP
declare -A PHASE_EMOJI

for i in "${!PHASES[@]}"; do
    AGENT_MAP["${PHASES[$i]}"]="${PHASE_FILES[$i]}"
    # ラベルから絵文字を抽出（最初の非ASCII文字列）
    local_label="${PHASE_LABELS[$i]}"
    PHASE_EMOJI["${PHASES[$i]}"]="${local_label%% *}"
done

# ─── 引数チェック ──────────────────────────────────────────────────

PHASE="${1:-}"
shift || true
PROMPT="${*:-}"

if [[ -z "$PHASE" ]] || [[ ! -v "AGENT_MAP[$PHASE]" ]]; then
    echo ""
    echo -e "${BOLD}使い方:${NC} $0 <phase> [prompt]"
    echo ""
    echo "フェーズ:"
    for i in "${!PHASES[@]}"; do
        echo -e "  ${CYAN}${PHASES[$i]}${NC}$(printf '%*s' $((12 - ${#PHASES[$i]})) '') ${PHASE_LABELS[$i]}"
    done
    echo ""
    echo "例:"
    echo "  $0 coder \"ContentProvider にページネーション追加\""
    echo "  $0 reviewer  # 現在の差分をレビュー"
    echo "  $0 tester \"新機能のユニットテスト追加\""
    echo ""
    exit 1
fi

AGENT_FILE="${AGENT_MAP[$PHASE]}"
EMOJI="${PHASE_EMOJI[$PHASE]}"

# ─── プロンプト構築 ────────────────────────────────────────────────

if [[ -z "$PROMPT" ]]; then
    case "$PHASE" in
        reviewer)
            PROMPT="以下の git diff を5層レビュー（セキュリティ・品質・パフォーマンス・保守性・HITL）してください。"
            PROMPT+=$'\n\n'"$(cd "$PROJECT_ROOT" && git --no-pager diff --stat 2>/dev/null)"
            ;;
        *)
            echo -e "${RED}❌${NC} プロンプトを指定してください"
            echo "  使い方: $0 $PHASE \"やりたいこと\""
            exit 1
            ;;
    esac
fi

# ─── Copilot CLI 実行 ──────────────────────────────────────────────

echo ""
echo -e "  ${BOLD}${EMOJI} ${PHASE^} エージェント${NC}"
echo -e "  ${DIM}定義: .github/ai-workflow/agents/${AGENT_FILE}${NC}"
echo -e "  ${DIM}プロンプト: ${PROMPT:0:80}...${NC}"
echo ""

FULL_PROMPT="あなたは ${PROJECT_NAME} プロジェクトの ${PHASE^} エージェントです。"

# プロジェクトガイドラインの参照
GUIDELINES_FILE="$PROJECT_ROOT/.github/copilot-instructions.md"
if [[ -f "$GUIDELINES_FILE" ]]; then
    FULL_PROMPT+=$'\n\n'"# プロジェクトガイドライン（必読）"$'\n'
    FULL_PROMPT+="以下のファイルにプロジェクト固有の規約が記載されています。作業前に確認してください:"$'\n'
    FULL_PROMPT+="  ${GUIDELINES_FILE}"$'\n'
fi

FULL_PROMPT+=$'\n\n'"# タスク"$'\n'"$PROMPT"

# ビルド・テストコマンドの追加（設定されている場合）
if [[ -n "${BUILD_COMMAND:-}" || -n "${TEST_COMMAND:-}" ]]; then
    FULL_PROMPT+=$'\n\n'"# ビルド・テストコマンド"$'\n'
    [[ -n "${BUILD_COMMAND:-}" ]] && FULL_PROMPT+="- ビルド: ${BUILD_COMMAND}"$'\n'
    [[ -n "${TEST_COMMAND:-}" ]] && FULL_PROMPT+="- テスト: ${TEST_COMMAND}"$'\n'
    [[ -n "${COVERAGE_COMMAND:-}" ]] && FULL_PROMPT+="- カバレッジ: ${COVERAGE_COMMAND}"$'\n'
    [[ -n "${LINT_COMMAND:-}" ]] && FULL_PROMPT+="- Lint: ${LINT_COMMAND}"$'\n'
fi

FULL_PROMPT+=$'\n\n'"# 指示"$'\n'"以下のエージェント定義の出力フォーマットに従って作業してください。"

# エージェント定義をインライン埋め込み（ファイル参照では読み込みが不確実なため）
local_agent_file="$AGENTS_DIR/${AGENT_FILE}"
if [[ -f "$local_agent_file" ]]; then
    FULL_PROMPT+=$'\n\n'"## エージェント定義"$'\n'
    FULL_PROMPT+="$(cat "$local_agent_file")"
else
    FULL_PROMPT+=$'\n'".github/ai-workflow/agents/${AGENT_FILE}"
fi

# Copilot CLI 引数構築
COPILOT_ARGS=(
    "--model" "$COPILOT_MODEL"
    "--add-dir" "$PROJECT_ROOT"
)

# 共通ツール（copilot.sh の COMMON_COPILOT_TOOLS / COMMON_DENY_TOOLS を再利用）
for tool in "${COMMON_COPILOT_TOOLS[@]}"; do
    COPILOT_ARGS+=("--allow-tool" "$tool")
done
for tool in "${COMMON_DENY_TOOLS[@]}"; do
    COPILOT_ARGS+=("--deny-tool" "$tool")
done

# フェーズ別書き込み権限
case "$PHASE" in
    coder)
        COPILOT_ARGS+=("--allow-tool" "write" "--allow-tool" "edit" "--allow-tool" "shell(chmod:*)")
        ;;
    *)
        # coder以外: write のみ（サマリー出力用）、edit は不許可
        COPILOT_ARGS+=("--allow-tool" "write")
        ;;
esac

# プロジェクト固有の追加ツール
while IFS= read -r tool; do
    [[ -n "$tool" ]] && COPILOT_ARGS+=("--allow-tool" "$tool")
done < <(get_phase_extra_tools "$PHASE")

echo -e "  ${BOLD}Copilot CLI を起動します...${NC}"
echo -e "  ${DIM}(終了するには /exit または Ctrl+C)${NC}"
echo ""

cd "$PROJECT_ROOT"
exec gh copilot -- "${COPILOT_ARGS[@]}" -i "$FULL_PROMPT"
