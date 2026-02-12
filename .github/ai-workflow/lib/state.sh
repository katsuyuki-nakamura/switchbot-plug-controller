#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# state.sh — セッション・状態管理
# ═══════════════════════════════════════════════════════════════════
[[ -n "${_LIB_STATE_LOADED:-}" ]] && return
_LIB_STATE_LOADED=1

# ─── セッション初期化 ──────────────────────────────────────────────
init_session() {
    local description="$1"
    local session_id
    session_id="$(date '+%Y%m%d_%H%M%S')"
    local session_dir="$SESSIONS_DIR/$session_id"

    mkdir -p "$session_dir"

    # DESCRIPTION はマルチライン・特殊文字を含むため別ファイルに保存
    echo "$description" > "$session_dir/description.txt"

    # Issue 本文ファイルをセッションにコピー
    if [[ -n "${ISSUE_CONTEXT_FILE:-}" && -f "${ISSUE_CONTEXT_FILE:-}" ]]; then
        cp "$ISSUE_CONTEXT_FILE" "$session_dir/issue_context.md"
        rm -f "$ISSUE_CONTEXT_FILE"
    fi

    # Issue 番号を DESCRIPTION から抽出
    local issue_num=""
    if [[ "$description" =~ Issue\ #([0-9]+) ]]; then
        issue_num="${BASH_REMATCH[1]}"
    fi

    local workflow_branch="${WORKFLOW_BRANCH:-}"
    local original_branch="${ORIGINAL_BRANCH:-}"

    # フェーズ別状態の初期値を動的に生成
    # 注意: ループ変数に phase を使うと呼び出し元の local phase を
    # Bashの動的スコーピングで上書きするため _p を使用
    local phase_statuses=""
    for _p in "${PHASES[@]}"; do
        phase_statuses+="PHASE_STATUS_${_p}=pending"$'\n'
    done

    # 条件付きフェーズのスキップフラグを動的に生成
    local skip_flags=""
    for i in "${!PHASES[@]}"; do
        if [[ "${PHASE_REQUIRED[$i]}" == "conditional" ]]; then
            skip_flags+="SKIP_${PHASES[$i]}=false"$'\n'
        fi
    done

    local tmp_state
    tmp_state="$(mktemp "${STATE_FILE}.XXXXXX")"
    cat > "$tmp_state" <<EOF
SESSION_ID=$session_id
ISSUE_NUMBER=$issue_num
CURRENT_PHASE_INDEX=0
REVIEWER_RETRY_COUNT=0
${phase_statuses}${skip_flags}AUTO_MODE=${AUTO_MODE:-false}
WORKFLOW_BRANCH=$workflow_branch
ORIGINAL_BRANCH=$original_branch
STARTED_AT=$(date -Iseconds)
EOF
    mv -f "$tmp_state" "$STATE_FILE"

    # 初期コンテキスト保存
    {
        echo "# ワークフローコンテキスト"
        echo ""
        echo "- **タスク**: (description.txt 参照)"
        echo "- **開始日時**: $(date '+%Y-%m-%d %H:%M:%S')"
        echo "- **プロジェクト**: ${PROJECT_NAME}"
        echo ""
        echo "## 現在のGit状態"
        echo ""
        echo '```'
        (cd "$PROJECT_ROOT" && git status --short 2>/dev/null || echo "(git未初期化)")
        echo '```'
        echo ""
        echo "## ブランチ"
        echo ""
        echo '```'
        (cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "(不明)")
        echo '```'
        echo ""
        echo "## タスク詳細"
        echo ""
        echo "$description"
    } > "$session_dir/00_context.md"

    echo "$session_id"
}

# ─── 状態ロード ────────────────────────────────────────────────────
load_state() {
    if [[ ! -f "$STATE_FILE" ]]; then
        log_error "アクティブなセッションがありません。先に 'start' を実行してください。"
        exit 1
    fi
    if [[ ! -s "$STATE_FILE" ]]; then
        log_error "セッションファイルが空です。'start' で新しいセッションを開始してください。"
        rm -f "$STATE_FILE"
        exit 1
    fi
    # shellcheck disable=SC1090
    source "$STATE_FILE"
    if [[ -z "${SESSION_ID:-}" ]]; then
        log_error "セッションファイルが破損しています。'start' で新しいセッションを開始してください。"
        rm -f "$STATE_FILE"
        exit 1
    fi
    # DESCRIPTION は別ファイルから読み込み
    local desc_file="$SESSIONS_DIR/$SESSION_ID/description.txt"
    if [[ -f "$desc_file" ]]; then
        DESCRIPTION="$(cat "$desc_file")"
    else
        DESCRIPTION="(説明なし)"
    fi
}

# ─── 状態保存 ──────────────────────────────────────────────────────
save_state() {
    # フェーズ別状態を動的に生成
    # 注意: ループ変数に phase を使うと呼び出し元の local phase を
    # Bashの動的スコーピングで上書きするため _p を使用
    local phase_statuses=""
    for _p in "${PHASES[@]}"; do
        local var="PHASE_STATUS_$_p"
        phase_statuses+="PHASE_STATUS_${_p}=${!var:-pending}"$'\n'
    done

    # 条件付きフェーズのスキップフラグを動的に生成
    local skip_flags=""
    for i in "${!PHASES[@]}"; do
        if [[ "${PHASE_REQUIRED[$i]}" == "conditional" ]]; then
            local skip_var="SKIP_${PHASES[$i]}"
            skip_flags+="SKIP_${PHASES[$i]}=${!skip_var:-false}"$'\n'
        fi
    done

    local tmp_state
    tmp_state="$(mktemp "${STATE_FILE}.XXXXXX")"
    cat > "$tmp_state" <<EOF
SESSION_ID=$SESSION_ID
ISSUE_NUMBER=${ISSUE_NUMBER:-}
CURRENT_PHASE_INDEX=$CURRENT_PHASE_INDEX
REVIEWER_RETRY_COUNT=${REVIEWER_RETRY_COUNT:-0}
${phase_statuses}${skip_flags}AUTO_MODE=${AUTO_MODE:-false}
WORKFLOW_BRANCH=${WORKFLOW_BRANCH:-}
ORIGINAL_BRANCH=${ORIGINAL_BRANCH:-}
STARTED_AT=$STARTED_AT
EOF
    mv -f "$tmp_state" "$STATE_FILE"

    # DESCRIPTION を別ファイルに保存
    local desc_file="$SESSIONS_DIR/$SESSION_ID/description.txt"
    if [[ -n "${DESCRIPTION:-}" ]]; then
        echo "$DESCRIPTION" > "$desc_file"
    fi
}

# ─── フェーズ状態の取得・設定 ──────────────────────────────────────
get_phase_status() {
    local phase="$1"
    local var="PHASE_STATUS_$phase"
    echo "${!var:-pending}"
}

set_phase_status() {
    local phase="$1"
    local status="$2"
    declare -g "PHASE_STATUS_${phase}=${status}"
}

get_session_dir() {
    echo "$SESSIONS_DIR/$SESSION_ID"
}

# ─── ステータス表示 ────────────────────────────────────────────────
show_status() {
    echo ""
    echo -e "  ${BOLD}セッション:${NC} $SESSION_ID"
    echo -e "  ${BOLD}タスク:${NC}     $DESCRIPTION"
    echo -e "  ${BOLD}開始:${NC}       $STARTED_AT"
    echo ""
    separator

    for i in "${!PHASES[@]}"; do
        local phase="${PHASES[$i]}"
        local status
        status="$(get_phase_status "$phase")"
        local label="${PHASE_LABELS[$i]}"
        local indicator=""

        case "$status" in
            completed) indicator="${GREEN}● 完了${NC}" ;;
            running)   indicator="${YELLOW}◉ 実行中${NC}" ;;
            skipped)   indicator="${DIM}○ スキップ${NC}" ;;
            aborted)   indicator="${RED}✗ 中断${NC}" ;;
            pending)   indicator="${DIM}○ 待機${NC}" ;;
            *)         indicator="${DIM}○ ---${NC}" ;;
        esac

        local arrow=""
        if [[ $i -eq $CURRENT_PHASE_INDEX && "$status" != "completed" && "$status" != "skipped" ]]; then
            arrow="${BOLD}→ ${NC}"
        else
            arrow="  "
        fi

        echo -e "  ${arrow}${indicator}  ${label}"
    done

    separator
    echo ""

    local current_branch
    current_branch="$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "unknown")"
    echo -e "  ${BOLD}Git:${NC}"
    echo -e "  ${YELLOW}🌿 ブランチ: ${current_branch}${NC}"
    if [[ -n "${ORIGINAL_BRANCH:-}" && "$current_branch" != "${ORIGINAL_BRANCH:-}" ]]; then
        echo -e "  ${DIM}   (元のブランチ: ${ORIGINAL_BRANCH})${NC}"
    fi
    local changes
    changes="$(cd "$PROJECT_ROOT" && git status --short 2>/dev/null | wc -l)"
    echo -e "  未コミット変更: ${changes} ファイル"
    echo ""
}
