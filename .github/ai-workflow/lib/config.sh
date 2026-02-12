#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# config.sh — 設定ロード・パス解決
# ═══════════════════════════════════════════════════════════════════
[[ -n "${_LIB_CONFIG_LOADED:-}" ]] && return
_LIB_CONFIG_LOADED=1

# common.sh が先にロードされていること
[[ -z "${_LIB_COMMON_LOADED:-}" ]] && {
    echo "ERROR: common.sh must be loaded before config.sh" >&2; exit 1
}

# ─── パス解決 ──────────────────────────────────────────────────────
# FRAMEWORK_DIR は呼び出し元で設定済みであること
if [[ -z "${FRAMEWORK_DIR:-}" ]]; then
    echo "ERROR: FRAMEWORK_DIR is not set" >&2; exit 1
fi

PROJECT_ROOT="${PROJECT_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || (cd "$FRAMEWORK_DIR/.." && pwd))}"
GITHUB_DIR="$PROJECT_ROOT/.github"
AGENTS_DIR="${AGENTS_DIR:-$FRAMEWORK_DIR/agents}"
SESSIONS_DIR="${SESSIONS_DIR:-$FRAMEWORK_DIR/.sessions}"
STATE_FILE="$SESSIONS_DIR/current_session.env"

# ─── デフォルト設定のロード ────────────────────────────────────────
if [[ -f "$FRAMEWORK_DIR/defaults.conf" ]]; then
    # shellcheck disable=SC1091
    source "$FRAMEWORK_DIR/defaults.conf"
fi

# ─── プロジェクト固有設定のロード ──────────────────────────────────
# project/config.conf があればオーバーライド
PROJECT_CONF="$FRAMEWORK_DIR/project/config.conf"
if [[ -f "$PROJECT_CONF" ]]; then
    # shellcheck disable=SC1090
    source "$PROJECT_CONF"
fi

# ─── 環境変数による最終オーバーライド ──────────────────────────────
COPILOT_MODEL="${COPILOT_MODEL:-${DEFAULT_MODEL:-claude-opus-4.6}}"
PROJECT_NAME="${PROJECT_NAME:-$(basename "$PROJECT_ROOT")}"

# ─── フェーズカラーの解決 ──────────────────────────────────────────
# PHASE_COLOR_NAMES (色名配列) → PHASE_COLORS (ANSIコード配列) に変換
if [[ -z "${PHASE_COLORS+x}" ]] || [[ ${#PHASE_COLORS[@]} -eq 0 ]]; then
    if [[ -n "${PHASE_COLOR_NAMES+x}" ]] && [[ ${#PHASE_COLOR_NAMES[@]} -gt 0 ]]; then
        PHASE_COLORS=()
        for color_name in "${PHASE_COLOR_NAMES[@]}"; do
            PHASE_COLORS+=("$(resolve_color "$color_name")")
        done
    fi
fi

# ─── フェーズ数の整合性チェック ────────────────────────────────────
_validate_phases() {
    local n=${#PHASES[@]}
    local errors=()
    [[ ${#PHASE_FILES[@]} -ne $n ]]        && errors+=("PHASE_FILES")
    [[ ${#PHASE_LABELS[@]} -ne $n ]]       && errors+=("PHASE_LABELS")
    [[ ${#PHASE_DESCRIPTIONS[@]} -ne $n ]] && errors+=("PHASE_DESCRIPTIONS")
    [[ ${#PHASE_REQUIRED[@]} -ne $n ]]     && errors+=("PHASE_REQUIRED")
    [[ ${#PHASE_COLORS[@]} -ne $n ]]       && errors+=("PHASE_COLORS")

    if [[ ${#errors[@]} -gt 0 ]]; then
        log_error "フェーズ配列の長さが不一致です (PHASES=$n): ${errors[*]}"
        exit 1
    fi
}
_validate_phases

# ─── ヘルパー: フェーズ名からインデックスを検索 ───────────────────
find_phase_index() {
    local target="$1"
    for i in "${!PHASES[@]}"; do
        if [[ "${PHASES[$i]}" == "$target" ]]; then
            echo "$i"
            return 0
        fi
    done
    return 1
}

# ─── ヘルパー: フェーズ用の追加ツール配列を取得 ───────────────────
get_phase_extra_tools() {
    local phase="$1"
    local var_name
    var_name="$(echo "${phase^^}" | tr '-' '_')_EXTRA_TOOLS"

    # 間接参照で配列を取得
    local -n arr="${var_name}" 2>/dev/null || true
    local count=0
    count="${#arr[@]}" 2>/dev/null || count=0
    if [[ $count -gt 0 ]]; then
        printf '%s\n' "${arr[@]}"
    fi
}
