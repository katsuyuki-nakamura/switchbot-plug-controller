#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# common.sh — 共通ユーティリティ: 色定義, ログ, UI
# ═══════════════════════════════════════════════════════════════════
[[ -n "${_LIB_COMMON_LOADED:-}" ]] && return
_LIB_COMMON_LOADED=1

# ─── 色定義 ────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

# ─── ログ関数 ──────────────────────────────────────────────────────
log_info()  { echo -e "${BLUE}ℹ${NC}  $*"; }
log_ok()    { echo -e "${GREEN}✅${NC} $*"; }
log_warn()  { echo -e "${YELLOW}⚠️${NC}  $*"; }
log_error() { echo -e "${RED}❌${NC} $*"; }
log_phase() { echo -e "${BOLD}${1}▶ ${2}${NC}"; }

# ─── 色名 → ANSIコード変換 ────────────────────────────────────────
resolve_color() {
    case "$1" in
        red)     echo "$RED" ;;
        green)   echo "$GREEN" ;;
        yellow)  echo "$YELLOW" ;;
        blue)    echo "$BLUE" ;;
        magenta) echo "$MAGENTA" ;;
        cyan)    echo "$CYAN" ;;
        *)       echo "$NC" ;;
    esac
}

# ─── UI ────────────────────────────────────────────────────────────
banner() {
    local current_branch
    current_branch="$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "unknown")"
    local project_name="${PROJECT_NAME:-$(basename "$PROJECT_ROOT")}"

    # 表示幅の計算（マルチバイト文字を考慮した簡易調整）
    local pad_project=$((40 - ${#project_name}))
    local pad_branch=$((36 - ${#current_branch}))
    [[ $pad_project -lt 0 ]] && pad_project=1
    [[ $pad_branch -lt 0 ]] && pad_branch=1

    echo ""
    echo -e "${BOLD}${CYAN}╔══════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${CYAN}║${NC}  ${BOLD}🤖 Multi-Agent Workflow Orchestrator${NC}                   ${BOLD}${CYAN}║${NC}"
    echo -e "${BOLD}${CYAN}║${NC}  ${DIM}Project: ${project_name}${NC}$(printf '%*s' $pad_project '')${BOLD}${CYAN}║${NC}"
    echo -e "${BOLD}${CYAN}║${NC}  ${YELLOW}🌿 ブランチ: ${current_branch}${NC}$(printf '%*s' $pad_branch '')${BOLD}${CYAN}║${NC}"
    if [[ "${AUTO_MODE:-false}" == "true" ]]; then
    echo -e "${BOLD}${CYAN}║${NC}  ${GREEN}🚀 モード: 全自動（push/PR 前に確認）${NC}              ${BOLD}${CYAN}║${NC}"
    fi
    if [[ "${NO_PROMPT:-false}" == "true" ]]; then
    echo -e "${BOLD}${CYAN}║${NC}  ${GREEN}🤖 モード: 非対話（プロンプト自動応答）${NC}            ${BOLD}${CYAN}║${NC}"
    fi
    echo -e "${BOLD}${CYAN}╚══════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

# ─── 非対話モード ──────────────────────────────────────────────────
# NO_PROMPT=true の場合、read プロンプトを出さずにデフォルト値を自動選択する。
# 使い方: auto_default_read <変数名> <デフォルト値> <プロンプト文字列>
#   NO_PROMPT=true  → プロンプトを表示せず、デフォルト値をセット
#   NO_PROMPT=false → 通常通り read で入力を受け付ける
auto_default_read() {
    local _var_name="$1"
    local _default="$2"
    local _prompt="$3"

    if [[ "${NO_PROMPT:-false}" == "true" ]]; then
        log_info "[非対話] 自動応答: '${_default}'"
        printf -v "$_var_name" '%s' "$_default"
    else
        read -r -p "$(echo -e "$_prompt")" "$_var_name" </dev/tty
    fi
}

separator() {
    echo -e "${DIM}──────────────────────────────────────────────────────────${NC}"
}
