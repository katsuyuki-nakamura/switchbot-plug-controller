#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# agent-flow.sh — マルチエージェント開発ワークフロー オーケストレータ
# ═══════════════════════════════════════════════════════════════════
# 使い方:
#   .github/ai-workflow/bin/agent-flow.sh start "タスクの説明"
#   .github/ai-workflow/bin/agent-flow.sh start --auto "タスクの説明"
#   .github/ai-workflow/bin/agent-flow.sh next
#   .github/ai-workflow/bin/agent-flow.sh status
#   .github/ai-workflow/bin/agent-flow.sh commit "コミットメッセージ"
#   .github/ai-workflow/bin/agent-flow.sh retry
#   .github/ai-workflow/bin/agent-flow.sh skip
#   .github/ai-workflow/bin/agent-flow.sh abort
#   .github/ai-workflow/bin/agent-flow.sh resume [session_id]
#
# 参考: https://github.com/yohey-w/multi-agent-shogun
# ═══════════════════════════════════════════════════════════════════

set -euo pipefail

# ─── フレームワーク初期化 ──────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAMEWORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ライブラリ読み込み
source "$FRAMEWORK_DIR/lib/common.sh"
source "$FRAMEWORK_DIR/lib/config.sh"
source "$FRAMEWORK_DIR/lib/state.sh"
source "$FRAMEWORK_DIR/lib/prompt.sh"
source "$FRAMEWORK_DIR/lib/copilot.sh"
source "$FRAMEWORK_DIR/lib/git_ops.sh"

# ─── フェーズスキップ判定 ──────────────────────────────────────────

should_skip_phase() {
    local phase="$1"
    local skip_var="SKIP_${phase}"
    if [[ "${!skip_var:-false}" == "true" ]]; then
        return 0
    fi
    return 1
}

# Planner 出力から条件付きフェーズの要否を判定
check_conditional_phase_needed() {
    local phase="$1"
    local session_dir
    session_dir="$(get_session_dir)"
    local planner_summary="$session_dir/01_planner_summary.md"
    local planner_output="$session_dir/01_planner_output.md"

    if [[ ! -f "$planner_output" && ! -f "$planner_summary" ]]; then
        log_info "Planner 出力なし → ${phase} をスキップ"
        declare -g "SKIP_${phase}=true"
        save_state
        return 1
    fi

    # 構造化メタデータ優先: <!-- PHASE_DECISION: architect=required, designer=skip -->
    # summary を最優先でパース（テンプレート例文混入リスクが低い）
    # output はフォールバック（--share 出力にはプロンプト例文も含まれるため tail -1 で最後のマッチを採用）
    # gh copilot はHTMLコメントをエスケープ (\<!-- --\>) する場合があるため両方対応
    local phase_decision=""
    for check_file in "$planner_summary" "$planner_output"; do
        if [[ -f "$check_file" ]]; then
            phase_decision=$(grep -oE '\\?<!-- PHASE_DECISION:.*--\\?>' "$check_file" 2>/dev/null | tail -1 || true)
            [[ -n "$phase_decision" ]] && break
        fi
    done
    if [[ -n "$phase_decision" ]]; then
        if echo "$phase_decision" | grep -qi "${phase}=required"; then
            log_info "構造化メタデータ: ${phase^} フェーズが必要"
            return 0
        elif echo "$phase_decision" | grep -qi "${phase}=skip"; then
            log_info "構造化メタデータ: ${phase^} フェーズは不要 → スキップ"
            declare -g "SKIP_${phase}=true"
            save_state
            return 1
        fi
    fi

    # フォールバック: 自然言語パース
    # summary → output の順で「### <Phase> 判断」セクションを検索
    local phase_capitalized="${phase^}"
    local search_file=""
    for _f in "$planner_summary" "$planner_output"; do
        if [[ -f "$_f" ]]; then
            search_file="$_f"
            break
        fi
    done

    if [[ -z "$search_file" ]]; then
        log_info "${phase_capitalized} の要否が不明 → スキップ"
        declare -g "SKIP_${phase}=true"
        save_state
        return 1
    fi

    local section
    section=$(sed -n "/^#\{1,4\}\s*${phase_capitalized}\s*判断/Ip" "$search_file" 2>/dev/null | head -10 || true)
    # セクション全体を取得（見出しから次の見出しまで）
    if [[ -z "$section" ]]; then
        section=$(sed -n "/^#\{1,4\}\s*${phase_capitalized}\s*判断/I,/^#/p" "$search_file" 2>/dev/null | head -10 || true)
    fi

    if [[ -n "$section" ]]; then
        if echo "$section" | grep -qi -E '(不要|skip|unnecessary|スキップ|no.*(need|require))'; then
            log_info "Planner の判定: ${phase_capitalized} フェーズは不要 → スキップ"
            declare -g "SKIP_${phase}=true"
            save_state
            return 1
        fi
        if echo "$section" | grep -qi -E '(必要|required|必須|need)'; then
            log_info "Planner の判定: ${phase_capitalized} フェーズが必要"
            return 0
        fi
    fi

    # 同一行パターン
    if grep -vi '判断してください' "$search_file" 2>/dev/null | grep -qi -E "${phase}.*(不要|skip|unnecessary|スキップ)"; then
        log_info "Planner の判定: ${phase_capitalized} フェーズは不要 → スキップ"
        declare -g "SKIP_${phase}=true"
        save_state
        return 1
    fi

    if grep -vi '判断してください' "$search_file" 2>/dev/null | grep -qi -E "${phase}.*(必要|required|必須)"; then
        log_info "Planner の判定: ${phase_capitalized} フェーズが必要"
        return 0
    fi

    log_info "${phase_capitalized} の要否が不明 → スキップ"
    declare -g "SKIP_${phase}=true"
    save_state
    return 1
}

# Reviewer がブロック判定を出したか判定
check_reviewer_blocked() {
    local phase_index="$1"
    local session_dir
    session_dir="$(get_session_dir)"
    local phase_num
    phase_num=$(printf "%02d" $((phase_index + 1)))
    local summary_file="$session_dir/${phase_num}_reviewer_summary.md"

    # 構造化メタデータ優先: <!-- REVIEW_VERDICT: blocked -->
    # 注意: --share 出力にはプロンプト例文も含まれるため tail -1 で最後のマッチ（AI実出力）を採用
    # また gh copilot はHTMLコメントをエスケープ (\<!-- --\>) する場合があるため両方対応
    for check_file in "$summary_file" "$session_dir/${phase_num}_reviewer_output.md"; do
        if [[ -f "$check_file" ]]; then
            local verdict
            verdict=$(grep -oE '\\?<!-- REVIEW_VERDICT:.*--\\?>' "$check_file" 2>/dev/null | tail -1 || true)
            if [[ -n "$verdict" ]]; then
                if echo "$verdict" | grep -qi "blocked"; then
                    return 0
                else
                    return 1
                fi
            fi
        fi
    done

    # フォールバック: 自然言語パース
    if [[ -f "$summary_file" ]]; then
        if grep -qi -E '^\*{0,2}判定[^:：]*[:：]\s*\*{0,2}\s*(🚫|❌|⛔)?\s*ブロック' "$summary_file" 2>/dev/null; then
            return 0
        fi
        if grep -qi -E '^\*{0,2}判定[^:：]*[:：]\s*\*{0,2}\s*(✅|⚠️)?\s*(承認|注意)' "$summary_file" 2>/dev/null; then
            return 1
        fi
    fi

    local output_file="$session_dir/${phase_num}_reviewer_output.md"
    if [[ -f "$output_file" ]]; then
        if grep -qi -E '^\*{0,2}判定[^:：]*[:：]\s*\*{0,2}\s*(🚫|❌|⛔)?\s*ブロック' "$output_file" 2>/dev/null; then
            return 0
        fi
    fi

    return 1
}

# ─── 対話的ステップ間介入 ──────────────────────────────────────────

pause_for_review() {
    local phase="$1"
    local next_phase="$2"

    # AUTO_MODE: Planner 以外はフェーズ間の停止をスキップ
    if [[ "${AUTO_MODE:-false}" == "true" && "$phase" != "planner" ]]; then
        echo ""
        log_info "${PHASE_LABELS[$CURRENT_PHASE_INDEX]} 完了 → 次のフェーズへ自動遷移 (auto mode)"
        return 0
    fi

    # NO_PROMPT: すべてのフェーズでデフォルト（次へ）を自動選択
    if [[ "${NO_PROMPT:-false}" == "true" ]]; then
        echo ""
        log_info "${PHASE_LABELS[$CURRENT_PHASE_INDEX]} 完了 → 次のフェーズへ自動遷移 (no-prompt mode)"
        return 0
    fi

    local session_dir
    session_dir="$(get_session_dir)"
    local phase_num
    phase_num=$(printf "%02d" $((CURRENT_PHASE_INDEX + 1)))
    local output_file="$session_dir/${phase_num}_${phase}_output.md"

    echo ""
    separator
    echo -e "  ${BOLD}${PHASE_LABELS[$CURRENT_PHASE_INDEX]} フェーズ完了${NC}"
    local _current_branch
    _current_branch="$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "unknown")"
    echo -e "  ${YELLOW}🌿 ブランチ: ${_current_branch}${NC}"

    if [[ -f "$output_file" ]]; then
        echo ""
        echo -e "  ${BOLD}📄 出力プレビュー:${NC}"
        echo -e "  ${DIM}$(head -10 "$output_file" | sed 's/^/  /')${NC}"
        if [[ $(wc -l < "$output_file") -gt 10 ]]; then
            echo -e "  ${DIM}  ... (全 $(wc -l < "$output_file") 行)${NC}"
        fi
    fi
    separator
    echo ""
    echo -e "  操作を選択してください:"
    echo ""
    echo -e "    ${GREEN}[Enter]${NC}  → 次のフェーズ (${next_phase}) に進む"
    echo -e "    ${YELLOW}f${NC}        → フィードバックして現フェーズをやり直し"
    echo -e "    ${YELLOW}F${NC}        → フィードバックを次フェーズに引き継ぎ"
    echo -e "    ${CYAN}o${NC}        → フェーズ出力の全文を表示"
    echo -e "    ${BLUE}d${NC}        → git diff を表示"
    echo -e "    ${CYAN}s${NC}        → 現在のステータスを表示"
    echo -e "    ${MAGENTA}r${NC}        → 現在のフェーズをリトライ（フィードバックなし）"
    echo -e "    ${RED}q${NC}        → ワークフローを中断"
    echo -e "    ${DIM}           (コミットは Coder/Tester/Reviewer 完了時に自動実行)${NC}"
    echo ""

    while true; do
        read -r -p "$(echo -e "${BOLD}> ${NC}")" choice </dev/tty
        case "$choice" in
            ""|n|next)
                return 0
                ;;
            o|output)
                echo ""
                if [[ -f "$output_file" ]]; then
                    echo -e "  ${BOLD}📄 ${PHASE_LABELS[$CURRENT_PHASE_INDEX]} 出力:${NC}"
                    separator
                    cat "$output_file"
                    separator
                else
                    log_warn "出力ファイルがありません"
                fi
                echo ""
                ;;
            d|diff)
                echo ""
                (cd "$PROJECT_ROOT" && git --no-pager diff --stat) || true
                echo ""
                ;;
            s|status)
                show_status
                ;;
            f|feedback)
                echo ""
                echo -e "  ${BOLD}💬 フィードバックを入力してください（空行で終了）:${NC}"
                local feedback_text=""
                local fb_line
                while IFS= read -r fb_line </dev/tty; do
                    [[ -z "$fb_line" ]] && break
                    feedback_text+="$fb_line"$'\n'
                done
                if [[ -n "$feedback_text" ]]; then
                    local feedback_file="$session_dir/human_feedback.md"
                    echo "" >> "$feedback_file"
                    echo "## フィードバック (${PHASE_LABELS[$CURRENT_PHASE_INDEX]} へ差し戻し, $(date '+%H:%M:%S'))" >> "$feedback_file"
                    echo "" >> "$feedback_file"
                    echo "$feedback_text" >> "$feedback_file"
                    log_ok "フィードバックを保存 → ${PHASE_LABELS[$CURRENT_PHASE_INDEX]} をリトライします"
                    return 1
                else
                    log_warn "フィードバックが空のため保存しませんでした"
                fi
                echo ""
                ;;
            F)
                echo ""
                echo -e "  ${BOLD}💬 次フェーズへのフィードバックを入力してください（空行で終了）:${NC}"
                local feedback_text=""
                local fb_line
                while IFS= read -r fb_line </dev/tty; do
                    [[ -z "$fb_line" ]] && break
                    feedback_text+="$fb_line"$'\n'
                done
                if [[ -n "$feedback_text" ]]; then
                    local feedback_file="$session_dir/human_feedback.md"
                    echo "" >> "$feedback_file"
                    echo "## フィードバック (${PHASE_LABELS[$CURRENT_PHASE_INDEX]} 完了後, $(date '+%H:%M:%S'))" >> "$feedback_file"
                    echo "" >> "$feedback_file"
                    echo "$feedback_text" >> "$feedback_file"
                    log_ok "フィードバックを保存しました → 次フェーズのプロンプトに反映されます"
                else
                    log_warn "フィードバックが空のため保存しませんでした"
                fi
                echo ""
                ;;
            r|retry)
                return 1
                ;;
            q|quit|abort)
                log_warn "ワークフローを中断します"
                set_phase_status "$phase" "aborted"
                save_state
                cleanup_branch
                exit 0
                ;;
            *)
                echo -e "  ${DIM}無効な選択です${NC}"
                ;;
        esac
    done
}

# ─── メインコマンド ────────────────────────────────────────────────

cmd_start() {
    local args=("$@")
    local description=""
    for arg in "${args[@]}"; do
        if [[ "$arg" == "--auto" ]]; then
            AUTO_MODE=true
            export AUTO_MODE
        elif [[ "$arg" == "--no-prompt" ]]; then
            NO_PROMPT=true
            AUTO_MODE=true
            export NO_PROMPT AUTO_MODE
        else
            if [[ -z "$description" ]]; then
                description="$arg"
            else
                description="$description $arg"
            fi
        fi
    done

    if [[ -z "$description" ]]; then
        log_error "タスクの説明を指定してください"
        echo "  使い方: $0 start \"タスクの説明\""
        echo "  全自動: $0 start --auto \"タスクの説明\""
        exit 1
    fi

    banner

    # 既存セッションの確認
    if [[ -f "$STATE_FILE" && ! -s "$STATE_FILE" ]]; then
        rm -f "$STATE_FILE"
    fi

    # agent-from-issue.sh から渡された環境変数を保持
    # （load_state が前回セッションの値で上書きするのを防止）
    local _saved_workflow_branch="${WORKFLOW_BRANCH:-}"
    local _saved_original_branch="${ORIGINAL_BRANCH:-}"
    local _saved_auto_mode="${AUTO_MODE:-false}"

    if [[ -f "$STATE_FILE" ]]; then
        log_warn "既存のセッションがあります"
        load_state
        echo -e "  セッション: ${SESSION_ID}"
        echo -e "  タスク:     ${DESCRIPTION}"
        echo ""
        local answer=""
        auto_default_read answer "" "  上書きしますか？ ${BOLD}[y/N]: ${NC}"
        if [[ ! "$answer" =~ ^[Yy] ]]; then
            log_info "既存セッションを継続します。'next' で次のフェーズへ。"
            exit 0
        fi
    fi

    # agent-from-issue.sh から渡された値を復元
    # （load_state による前回セッション値の上書きを修正）
    if [[ -n "$_saved_workflow_branch" ]]; then
        WORKFLOW_BRANCH="$_saved_workflow_branch"
    fi
    if [[ -n "$_saved_original_branch" ]]; then
        ORIGINAL_BRANCH="$_saved_original_branch"
    fi
    AUTO_MODE="$_saved_auto_mode"

    local session_id
    session_id="$(init_session "$description")"

    log_ok "セッション開始: $session_id"
    echo -e "  タスク: $description"
    if [[ "${AUTO_MODE:-false}" == "true" ]]; then
        echo -e "  ${BOLD}${CYAN}モード: 🚀 全自動（push/PR 前に確認あり）${NC}"
    fi
    echo ""

    load_state

    issue_comment_start

    # 最初のフェーズを実行
    local first_phase="${PHASES[0]}"
    set_phase_status "$first_phase" "running"
    save_state

    issue_comment_phase_start "${PHASE_LABELS[0]}" 0
    run_copilot_phase "$first_phase" 0

    set_phase_status "$first_phase" "completed"
    save_state
    auto_commit_if_needed "$first_phase" "${PHASE_LABELS[0]}" 0
    issue_comment_phase_done "${PHASE_LABELS[0]}" "✅" "$first_phase" 0

    # 条件付きフェーズの要否を判定
    for i in "${!PHASES[@]}"; do
        if [[ "${PHASE_REQUIRED[$i]}" == "conditional" ]]; then
            check_conditional_phase_needed "${PHASES[$i]}" || true
        fi
    done

    # 次に実行されるフェーズを特定
    local next_after=1
    while [[ $next_after -lt ${#PHASES[@]} ]] && should_skip_phase "${PHASES[$next_after]}"; do
        next_after=$((next_after + 1))
    done
    if [[ $next_after -lt ${#PHASES[@]} ]]; then
        log_info "次のフェーズ: ${PHASE_LABELS[$next_after]}"
    fi

    if ! pause_for_review "$first_phase" "${PHASE_LABELS[$next_after]:-完了}"; then
        cmd_retry
        return
    fi

    cmd_next
}

# ─── イテレーティブなフェーズ進行（再帰呼び出しを回避） ──────────

# 単一フェーズを実行し、結果を返す
# 戻り値: 0=次へ進む, 1=リトライ要求, 2=完了/中断
_run_single_phase() {
    local next_index="$1"
    local phase="${PHASES[$next_index]}"

    CURRENT_PHASE_INDEX=$next_index
    set_phase_status "$phase" "running"
    save_state

    banner
    issue_comment_phase_start "${PHASE_LABELS[$next_index]}" "$next_index"
    run_copilot_phase "$phase" "$next_index"

    set_phase_status "$phase" "completed"
    save_state
    auto_commit_if_needed "$phase" "${PHASE_LABELS[$next_index]}" "$next_index"
    issue_comment_phase_done "${PHASE_LABELS[$next_index]}" "✅" "$phase" "$next_index"

    # Reviewer がブロック判定を出した場合、Coder へ差し戻し
    if [[ "$phase" == "reviewer" ]] && check_reviewer_blocked "$next_index"; then
        REVIEWER_RETRY_COUNT=$((${REVIEWER_RETRY_COUNT:-0} + 1))
        save_state

        if [[ $REVIEWER_RETRY_COUNT -ge ${MAX_REVIEWER_RETRIES:-3} ]]; then
            log_error "差し戻し回数が上限 (${MAX_REVIEWER_RETRIES:-3}) に達しました → HITL 介入が必要です"
            post_issue_comment "### 🚨 差し戻し上限到達 (${REVIEWER_RETRY_COUNT}/${MAX_REVIEWER_RETRIES:-3}) → 人間の介入が必要です"
            echo ""
            echo -e "  ${BOLD}${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
            echo -e "  ${BOLD}${RED}⚠️ 差し戻しループ上限到達${NC}"
            echo -e "  ${BOLD}${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
            echo -e "  差し戻し回数: ${REVIEWER_RETRY_COUNT}/${MAX_REVIEWER_RETRIES:-3}"
            echo -e "  Reviewer の指摘を人間が確認し、手動で対応してください。"
            echo -e "  対応後: ${BOLD}agent-flow.sh retry${NC} で継続"
            echo ""
            set_phase_status "reviewer" "aborted"
            save_state
            return 2
        fi

        log_warn "Reviewer がブロック判定 → Coder へ差し戻します (${REVIEWER_RETRY_COUNT}/${MAX_REVIEWER_RETRIES:-3})"
        post_issue_comment "### ⚠️ Reviewer ブロック判定 → Coder へ差し戻し (${REVIEWER_RETRY_COUNT}/${MAX_REVIEWER_RETRIES:-3})"

        local coder_index
        coder_index="$(find_phase_index "coder")" || {
            log_error "coder フェーズが見つかりません"
            return 2
        }

        CURRENT_PHASE_INDEX=$coder_index
        set_phase_status "coder" "running"
        save_state
        banner
        issue_comment_phase_start "${PHASE_LABELS[$coder_index]}" "$coder_index"
        run_copilot_phase "coder" "$coder_index"
        set_phase_status "coder" "completed"
        save_state
        auto_commit_if_needed "coder" "${PHASE_LABELS[$coder_index]}" "$coder_index"
        issue_comment_phase_done "${PHASE_LABELS[$coder_index]}" "✅ (差し戻し)" "coder" "$coder_index"

        # Tester から再実行するためインデックスを巻き戻し
        local tester_index
        tester_index="$(find_phase_index "tester")" || {
            log_error "tester フェーズが見つかりません"
            return 2
        }
        CURRENT_PHASE_INDEX=$((tester_index - 1))
        save_state
        return 0  # ループ続行（次のイテレーションで tester から再開）
    fi

    # 次のフェーズの存在確認
    local after_next=$((next_index + 1))
    while [[ $after_next -lt ${#PHASES[@]} ]] && should_skip_phase "${PHASES[$after_next]}"; do
        after_next=$((after_next + 1))
    done

    if [[ $after_next -ge ${#PHASES[@]} ]]; then
        return 2  # 全フェーズ完了
    fi

    if ! pause_for_review "$phase" "${PHASE_LABELS[$after_next]}"; then
        return 1  # リトライ要求
    fi

    return 0  # 次のフェーズへ
}

cmd_next() {
    load_state

    while true; do
        local next_index=$((CURRENT_PHASE_INDEX + 1))

        # スキップ対象のフェーズを飛ばす
        while [[ $next_index -lt ${#PHASES[@]} ]]; do
            local next_phase="${PHASES[$next_index]}"
            if should_skip_phase "$next_phase"; then
                log_info "${PHASE_LABELS[$next_index]} をスキップ"
                set_phase_status "$next_phase" "skipped"
                next_index=$((next_index + 1))
            else
                break
            fi
        done

        if [[ $next_index -ge ${#PHASES[@]} ]]; then
            cmd_finish
            return
        fi

        local result=0
        _run_single_phase "$next_index" || result=$?

        case $result in
            0) continue ;;       # 次のフェーズへ（ループ続行）
            1) cmd_retry; return ;;  # リトライ要求
            2) cmd_finish; return ;; # 完了/中断
        esac
    done
}

cmd_retry() {
    load_state

    while true; do
        local phase="${PHASES[$CURRENT_PHASE_INDEX]}"
        log_info "${PHASE_LABELS[$CURRENT_PHASE_INDEX]} をリトライ"

        set_phase_status "$phase" "running"
        save_state

        issue_comment_phase_start "${PHASE_LABELS[$CURRENT_PHASE_INDEX]}" "$CURRENT_PHASE_INDEX"
        run_copilot_phase "$phase" "$CURRENT_PHASE_INDEX"

        set_phase_status "$phase" "completed"
        save_state
        auto_commit_if_needed "$phase" "${PHASE_LABELS[$CURRENT_PHASE_INDEX]}" "$CURRENT_PHASE_INDEX"
        issue_comment_phase_done "${PHASE_LABELS[$CURRENT_PHASE_INDEX]}" "✅ (リトライ)" "$phase" "$CURRENT_PHASE_INDEX"

        local after_next=$((CURRENT_PHASE_INDEX + 1))
        while [[ $after_next -lt ${#PHASES[@]} ]] && should_skip_phase "${PHASES[$after_next]}"; do
            after_next=$((after_next + 1))
        done

        if [[ $after_next -ge ${#PHASES[@]} ]]; then
            cmd_finish
            return
        fi

        if ! pause_for_review "$phase" "${PHASE_LABELS[$after_next]}"; then
            continue  # リトライ要求 → ループ続行
        fi

        # 次のフェーズへ移行（cmd_next の中もループなのでスタックは深くならない）
        cmd_next
        return
    done
}

cmd_skip() {
    load_state

    local phase="${PHASES[$CURRENT_PHASE_INDEX]}"
    log_warn "${PHASE_LABELS[$CURRENT_PHASE_INDEX]} をスキップ"

    set_phase_status "$phase" "skipped"
    save_state

    cmd_next
}

cmd_status() {
    load_state
    show_status
}

cmd_commit() {
    local message="${1:-}"
    load_state

    if [[ -z "$message" ]]; then
        do_commit_interactive
    else
        (cd "$PROJECT_ROOT" && git add -A && git commit -m "$message") || {
            log_error "コミットに失敗しました"
            exit 1
        }
        log_ok "コミット完了: $message"
    fi
}

cmd_finish() {
    load_state

    echo ""
    echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${GREEN}║${NC}  ${BOLD}🎉 ワークフロー完了！${NC}                                   ${BOLD}${GREEN}║${NC}"
    echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════════════════╝${NC}"
    echo ""

    show_status

    local session_dir
    session_dir="$(get_session_dir)"

    # フェーズ結果テーブルを動的生成
    local phase_results=""
    for i in "${!PHASES[@]}"; do
        phase_results+="| ${PHASE_LABELS[$i]} | $(get_phase_status "${PHASES[$i]}") |"$'\n'
    done

    cat > "$session_dir/summary.md" <<EOF
# ワークフローサマリー

- **セッション**: $SESSION_ID
- **タスク**: $DESCRIPTION
- **開始**: $STARTED_AT
- **完了**: $(date -Iseconds)

## フェーズ結果

| フェーズ | 状態 |
|----------|------|
${phase_results}
## セッションファイル

$(ls -1 "$session_dir/" | sed 's/^/- /')
EOF

    log_ok "サマリー: $session_dir/summary.md"
    echo ""

    # 最終コミット
    local changes
    changes="$(cd "$PROJECT_ROOT" && git status --short 2>/dev/null | wc -l)"
    if [[ "$changes" -gt 0 ]]; then
        if [[ "${AUTO_MODE:-false}" == "true" ]]; then
            log_info "未コミットの変更を自動コミットします (auto mode)"
            local issue_ref=""
            [[ -n "${ISSUE_NUMBER:-}" ]] && issue_ref="#${ISSUE_NUMBER} "
            local task_summary=""
            if [[ -n "${DESCRIPTION:-}" ]]; then
                task_summary="$(echo "$DESCRIPTION" | head -1 | sed "s/^Issue #[0-9]*: //")"
            fi
            local auto_title="${issue_ref}${task_summary:-ワークフロー最終成果物}"
            local auto_body
            auto_body="$(cd "$PROJECT_ROOT" && git diff --stat HEAD 2>/dev/null || true)"
            if [[ -n "$auto_body" ]]; then
                (cd "$PROJECT_ROOT" && git add -A && git commit -m "$auto_title" -m "変更ファイル:
${auto_body}") || {
                    log_error "自動コミットに失敗しました"
                }
            else
                (cd "$PROJECT_ROOT" && git add -A && git commit -m "$auto_title") || {
                    log_error "自動コミットに失敗しました"
                }
            fi
            log_ok "自動コミット完了"
        else
            echo -e "  ${YELLOW}未コミットの変更が ${changes} ファイルあります${NC}"
            local answer=""
            auto_default_read answer "" "  コミットしますか？ ${BOLD}[y/N]: ${NC}"
            if [[ "$answer" =~ ^[Yy] ]]; then
                do_commit_interactive
            fi
        fi
    fi

    create_pull_request
    issue_comment_finish

    # ブランチを元に戻す
    local current_branch
    current_branch="$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "unknown")"
    if [[ -n "${ORIGINAL_BRANCH:-}" && "$current_branch" != "${ORIGINAL_BRANCH:-}" ]]; then
        echo ""
        log_info "元のブランチに戻ります: ${ORIGINAL_BRANCH}"
        (cd "$PROJECT_ROOT" && git checkout "${ORIGINAL_BRANCH}" 2>/dev/null) || {
            log_warn "ブランチ ${ORIGINAL_BRANCH} への切り替えに失敗しました"
            echo -e "  ${DIM}手動で: git checkout ${ORIGINAL_BRANCH}${NC}"
        }
        log_ok "ブランチ: ${ORIGINAL_BRANCH} に戻りました"
    fi
    echo ""
}

cmd_abort() {
    load_state

    log_warn "ワークフローを中断します"
    echo -e "  セッション: $SESSION_ID"
    echo ""
    local answer=""
    auto_default_read answer "" "  本当に中断しますか？ ${BOLD}[y/N]: ${NC}"
    if [[ "$answer" =~ ^[Yy] ]]; then
        local phase="${PHASES[$CURRENT_PHASE_INDEX]}"
        set_phase_status "$phase" "aborted"
        save_state
        log_ok "中断しました"
        cleanup_branch
    fi
}

cmd_resume() {
    local target_session="${1:-}"

    if [[ -n "$target_session" ]]; then
        if [[ ! -d "$SESSIONS_DIR/$target_session" ]]; then
            log_error "セッション $target_session が見つかりません"
            echo ""
            echo "  利用可能なセッション:"
            ls -1 "$SESSIONS_DIR/" 2>/dev/null | grep -v "current_session.env" | sed 's/^/    /'
            exit 1
        fi

        if [[ -f "$SESSIONS_DIR/$target_session/../current_session.env.bak_$target_session" ]]; then
            cp "$SESSIONS_DIR/$target_session/../current_session.env.bak_$target_session" "$STATE_FILE"
        else
            log_error "セッション $target_session の状態ファイルが見つかりません"
            exit 1
        fi
    fi

    load_state
    banner
    show_status

    log_info "'next' で次のフェーズに進めます"
}

cmd_list() {
    echo ""
    echo -e "  ${BOLD}セッション一覧:${NC}"
    echo ""

    if [[ ! -d "$SESSIONS_DIR" ]]; then
        echo "  (セッションなし)"
        return
    fi

    for dir in "$SESSIONS_DIR"/*/; do
        if [[ -d "$dir" ]]; then
            local sid
            sid="$(basename "$dir")"
            if [[ "$sid" == "*" ]]; then
                echo "  (セッションなし)"
                return
            fi
            local desc_file="$dir/description.txt"
            local desc=""
            if [[ -f "$desc_file" ]]; then
                desc="$(head -1 "$desc_file" 2>/dev/null || echo "")"
            fi
            echo -e "    ${CYAN}$sid${NC}  $desc"
        fi
    done
    echo ""
}

cmd_help() {
    banner
    echo "使い方: $0 <command> [args]"
    echo ""
    echo "コマンド:"
    echo -e "  ${GREEN}start${NC}  <description>       新しいワークフローを開始"
    echo -e "  ${GREEN}start${NC}  --auto <description> 全自動モード（push/PR 前に確認）"
    echo -e "  ${GREEN}start${NC}  --no-prompt <desc>   非対話モード（全プロンプトをデフォルト応答）"
    echo -e "  ${GREEN}next${NC}                        次のフェーズに進む"
    echo -e "  ${GREEN}retry${NC}                       現在のフェーズをリトライ"
    echo -e "  ${GREEN}skip${NC}                        現在のフェーズをスキップ"
    echo -e "  ${GREEN}status${NC}                      現在の状態を表示"
    echo -e "  ${GREEN}commit${NC} [message]            変更をコミット"
    echo -e "  ${GREEN}list${NC}                        セッション一覧"
    echo -e "  ${GREEN}resume${NC} [session_id]         セッションを再開"
    echo -e "  ${GREEN}abort${NC}                       ワークフローを中断"
    echo -e "  ${GREEN}help${NC}                        このヘルプを表示"
    echo ""
    echo "ワークフロー:"
    local flow=""
    for i in "${!PHASES[@]}"; do
        [[ -n "$flow" ]] && flow+=" → "
        flow+="${PHASE_COLORS[$i]}${PHASE_LABELS[$i]}${NC}"
    done
    echo -e "  $flow"
    echo ""
    echo "各フェーズ間で停止し、以下の介入が可能:"
    echo "  - 変更の確認 (git diff)"
    echo "  - フィードバック付きリトライ"
    echo "  - スキップ"
    echo ""
    echo "全自動モード (--auto):"
    echo "  フェーズ間の停止をスキップし、push/PR 前のみ確認"
    echo ""
    echo "非対話モード (--no-prompt):"
    echo "  --auto に加え、すべてのプロンプトをデフォルト値で自動応答"
    echo "  人間の介入なしで完全自動実行する場合に使用"
    echo ""
}

# ─── エントリポイント ──────────────────────────────────────────────

main() {
    mkdir -p "$SESSIONS_DIR"

    local command="${1:-help}"
    shift || true

    case "$command" in
        start)   cmd_start "$@" ;;
        next)    cmd_next ;;
        retry)   cmd_retry ;;
        skip)    cmd_skip ;;
        status)  cmd_status ;;
        commit)  cmd_commit "$*" ;;
        list)    cmd_list ;;
        resume)  cmd_resume "${1:-}" ;;
        abort)   cmd_abort ;;
        finish)  cmd_finish ;;
        help|-h|--help) cmd_help ;;
        *)
            log_error "不明なコマンド: $command"
            cmd_help
            exit 1
            ;;
    esac
}

main "$@"
