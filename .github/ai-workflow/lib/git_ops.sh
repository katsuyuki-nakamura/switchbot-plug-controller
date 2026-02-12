#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# git_ops.sh — Git操作・PR作成・Issue連携
# ═══════════════════════════════════════════════════════════════════
[[ -n "${_LIB_GIT_OPS_LOADED:-}" ]] && return
_LIB_GIT_OPS_LOADED=1

# ─── コミット ──────────────────────────────────────────────────────

do_commit_interactive() {
    echo ""
    (cd "$PROJECT_ROOT" && git --no-pager diff --stat) || true
    echo ""
    (cd "$PROJECT_ROOT" && git --no-pager status --short) || true
    echo ""

    read -r -p "$(echo -e "${BOLD}コミットメッセージ: ${NC}")" commit_msg </dev/tty
    if [[ -z "$commit_msg" ]]; then
        # NO_PROMPT モードでは自動コミットメッセージを生成
        if [[ "${NO_PROMPT:-false}" == "true" ]]; then
            local issue_ref=""
            [[ -n "${ISSUE_NUMBER:-}" ]] && issue_ref="#${ISSUE_NUMBER} "
            commit_msg="${issue_ref}ワークフロー成果物"
        else
            log_warn "コミットをスキップしました"
            return
        fi
    fi

    (cd "$PROJECT_ROOT" && git add -A && git commit -m "$commit_msg") || {
        log_error "コミットに失敗しました"
        return
    }

    log_ok "コミット完了"
}

# フェーズ出力ファイルから修正内容の要約を抽出
_extract_change_summary_from_output() {
    local phase="$1"
    local phase_index="$2"

    local session_dir
    session_dir="$(get_session_dir 2>/dev/null)" || return
    local phase_num
    phase_num=$(printf "%02d" $((phase_index + 1)))
    local output_file="$session_dir/${phase_num}_${phase}_output.md"

    if [[ ! -f "$output_file" ]]; then
        return
    fi

    # 出力ファイルから要約を抽出:
    #   1) "## " セクションヘッダーを収集（最大5つ）
    #   2) 箇条書き "- " の主要項目を収集（最大8つ）
    # ファイル全体から修正内容を示す行を優先的に抽出
    local summary_lines=""

    # 「変更」「修正」「追加」「削除」「実装」「テスト」「リファクタ」を含む箇条書きを優先抽出
    local key_lines
    key_lines="$(grep -E '^\s*[-*] .*(変更|修正|追加|削除|実装|テスト|リファクタ|fix|add|remove|implement|refactor|update)' "$output_file" 2>/dev/null \
        | sed 's/^[[:space:]]*//' | head -8)" || true

    if [[ -n "$key_lines" ]]; then
        summary_lines="$key_lines"
    else
        # フォールバック: ## ヘッダー + 直下の箇条書き
        local headers
        headers="$(grep -E '^##+ ' "$output_file" 2>/dev/null | head -5)" || true
        local bullets
        bullets="$(grep -E '^\s*[-*] ' "$output_file" 2>/dev/null | sed 's/^[[:space:]]*//' | head -8)" || true
        summary_lines="${headers}${headers:+$'\n'}${bullets}"
    fi

    # 空行除去・最大10行に制限
    echo "$summary_lines" | grep -v '^$' | head -10
}

# フェーズ完了後に変更があれば自動コミット
auto_commit_if_needed() {
    local phase="$1"
    local phase_label="$2"
    local phase_index="${3:-$CURRENT_PHASE_INDEX}"

    # AUTO_COMMIT_PHASES に含まれているか確認
    local should_commit=false
    for commit_phase in "${AUTO_COMMIT_PHASES[@]}"; do
        if [[ "$commit_phase" == "$phase" ]]; then
            should_commit=true
            break
        fi
    done

    if [[ "$should_commit" != "true" ]]; then
        return
    fi

    local changes
    changes="$(cd "$PROJECT_ROOT" && git status --short 2>/dev/null | wc -l)"

    if [[ "$changes" -eq 0 ]]; then
        return
    fi

    # ─── コミットメッセージ 1行目（件名） ─────────────────────────
    local commit_title=""
    local issue_ref=""
    if [[ -n "${ISSUE_NUMBER:-}" ]]; then
        issue_ref="#${ISSUE_NUMBER} "
    fi

    # タスク説明の1行目を取得（Issue #N: プレフィックスは除去）
    local task_summary=""
    if [[ -n "${DESCRIPTION:-}" ]]; then
        task_summary="$(echo "$DESCRIPTION" | head -1 | sed "s/^Issue #[0-9]*: //")"
    fi

    if [[ -n "$task_summary" ]]; then
        commit_title="${issue_ref}${task_summary} — ${phase_label}"
    else
        case "$phase" in
            coder)
                commit_title="${issue_ref}${phase_label}: 実装+テスト"
                ;;
            tester)
                commit_title="${issue_ref}${phase_label}: テスト検証"
                ;;
            reviewer)
                commit_title="${issue_ref}${phase_label}: レビュー指摘対応"
                ;;
            *)
                commit_title="${issue_ref}${phase_label} 完了"
                ;;
        esac
    fi

    # ─── コミットメッセージ 本文（修正内容の要約） ─────────────────
    local commit_body=""

    # フェーズ出力から修正内容要約を抽出
    local change_summary
    change_summary="$(_extract_change_summary_from_output "$phase" "$phase_index")" || true

    if [[ -n "$change_summary" ]]; then
        commit_body+="修正内容:"$'\n'"${change_summary}"$'\n'
    fi

    # 変更ファイル一覧（git diff --stat 形式）
    local diff_stat
    diff_stat="$(cd "$PROJECT_ROOT" && git diff --stat HEAD 2>/dev/null || git diff --stat --cached 2>/dev/null || true)"
    # untracked files も含める
    local untracked
    untracked="$(cd "$PROJECT_ROOT" && git ls-files --others --exclude-standard 2>/dev/null)" || true
    if [[ -n "$untracked" ]]; then
        local untracked_summary
        untracked_summary="$(echo "$untracked" | head -10 | sed 's/^/ new: /')"
        diff_stat="${diff_stat}${diff_stat:+$'\n'}${untracked_summary}"
    fi

    if [[ -n "$diff_stat" ]]; then
        commit_body+="${commit_body:+$'\n'}変更ファイル:"$'\n'"${diff_stat}"
    fi

    # ─── コミット実行 ─────────────────────────────────────────────
    log_info "変更 ${changes} ファイル → 自動コミット"

    if [[ -n "$commit_body" ]]; then
        (cd "$PROJECT_ROOT" && git add -A && git commit -m "$commit_title" -m "$commit_body") || {
            log_warn "自動コミット失敗（手動でコミットしてください）"
            return
        }
    else
        (cd "$PROJECT_ROOT" && git add -A && git commit -m "$commit_title") || {
            log_warn "自動コミット失敗（手動でコミットしてください）"
            return
        }
    fi

    log_ok "自動コミット: $commit_title"
}

# ─── Issue コメント ────────────────────────────────────────────────

post_issue_comment() {
    local body="$1"

    if [[ -z "${ISSUE_NUMBER:-}" ]]; then
        return
    fi

    if ! command -v gh &>/dev/null; then
        return
    fi

    (cd "$PROJECT_ROOT" && gh issue comment "$ISSUE_NUMBER" --body "$body") 2>/dev/null || {
        log_warn "Issue コメント投稿失敗（ネットワークエラーの可能性）"
    }
}

issue_comment_start() {
    local branch
    branch="$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "unknown")"

    # フェーズテーブルを動的に生成
    local phase_table=""
    for i in "${!PHASES[@]}"; do
        local required="${PHASE_REQUIRED[$i]}"
        local req_label="必須"
        [[ "$required" == "conditional" ]] && req_label="条件付き"
        phase_table+="| $((i + 1)) | ${PHASE_LABELS[$i]} | ${PHASE_DESCRIPTIONS[$i]} |"$'\n'
    done

    post_issue_comment "## 🤖 ワークフロー開始

- **セッション**: \`$SESSION_ID\`
- **ブランチ**: \`$branch\`
- **モデル**: \`$COPILOT_MODEL\`
- **開始時刻**: $(date '+%Y-%m-%d %H:%M')

### 実行フェーズ

| # | フェーズ | 内容 |
|---|----------|------|
${phase_table}"
}

issue_comment_phase_start() {
    local phase_label="$1"
    local phase_index="$2"
    local description="${PHASE_DESCRIPTIONS[$phase_index]}"

    post_issue_comment "### ${phase_label} 開始 ⏳

**内容**: ${description}"
}

issue_comment_phase_done() {
    local phase_label="$1"
    local phase_status="$2"
    local phase_name="$3"
    local phase_index="$4"

    local session_dir
    session_dir="$(get_session_dir)"
    local phase_num
    phase_num=$(printf "%02d" $((phase_index + 1)))
    local output_file="$session_dir/${phase_num}_${phase_name}_output.md"
    local summary_file="$session_dir/${phase_num}_${phase_name}_summary.md"

    local summary=""
    if [[ -f "$summary_file" ]]; then
        summary=$(cat "$summary_file" 2>/dev/null | head -c 2000 || true)
    elif [[ -f "$output_file" ]]; then
        summary=$(head -20 "$output_file" 2>/dev/null | head -c 500 || true)
    fi

    # git diff stat（コミット対象フェーズのみ）
    local diff_stat=""
    local is_commit_phase=false
    for cp in "${AUTO_COMMIT_PHASES[@]}"; do
        [[ "$cp" == "$phase_name" ]] && is_commit_phase=true
    done
    if [[ "$is_commit_phase" == "true" ]]; then
        diff_stat=$(cd "$PROJECT_ROOT" && git --no-pager diff HEAD~1 --stat 2>/dev/null | tail -5 || true)
    fi

    local body="### ${phase_label} 完了 — ${phase_status}"

    if [[ -n "$summary" ]]; then
        body+=$'\n\n'"$summary"
    fi

    if [[ -n "$diff_stat" ]]; then
        body+=$'\n\n'"<details><summary>変更ファイル</summary>"$'\n\n'
        body+='```'$'\n'"${diff_stat}"$'\n''```'
        body+=$'\n\n'"</details>"
    fi

    local stats
    stats="$(get_phase_stats "$phase_name" "$phase_index")"
    if [[ -n "$stats" ]]; then
        body+=$'\n\n'"<details><summary>📊 統計情報</summary>"$'\n\n'
        body+='```'$'\n'"${stats}"$'\n''```'
        body+=$'\n\n'"</details>"
    fi

    # コンテキスト消費量（全モデル: Peak推定 + 累積）
    local stats_file="$session_dir/${phase_num}_${phase_name}_stats.txt"
    if [[ -f "$stats_file" ]]; then
        local ctx_lines=""
        while IFS= read -r model_line; do
            local m_name
            m_name=$(echo "$model_line" | awk '{print $1}')
            [[ -z "$m_name" ]] && continue
            local m_ctx m_peak
            m_ctx=$(get_phase_context_usage "$stats_file" "$m_name")
            m_peak=$(get_phase_peak_context "$stats_file" "$m_name")
            if [[ -n "$m_ctx" && "$m_ctx" != "0" ]]; then
                local m_cw m_peak_f m_peak_pct m_cum_f indicator
                m_cw=$(get_model_context_window "$m_name")
                m_peak_f=$(format_token_count "$m_peak")
                m_peak_pct=$(awk "BEGIN { printf \"%.0f\", ($m_peak / $m_cw) * 100 }")
                m_cum_f=$(format_token_count "$m_ctx")
                indicator=""
                if [[ "$m_peak" -gt "$m_cw" ]]; then
                    indicator="🔴 "
                elif [[ "$m_peak_pct" -ge 80 ]]; then
                    indicator="🟡 "
                fi
                ctx_lines+=$'\n'"- ${indicator}\`${m_name}\`: Peak **${m_peak_f}** / $(format_token_count "$m_cw") (${m_peak_pct}%)  [累積 ${m_cum_f}]"
            fi
        done < <(sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' -e 's/\r//g' "$stats_file" | grep -E '^\s+(claude|gpt|o[0-9]|gemini)' 2>/dev/null || true)
        if [[ -n "$ctx_lines" ]]; then
            body+=$'\n\n'"**Context 消費量**:${ctx_lines}"
        fi
    fi

    post_issue_comment "$body"
}

issue_comment_finish() {
    local session_dir
    session_dir="$(get_session_dir)"
    local phase_summaries=""

    for i in "${!PHASES[@]}"; do
        local phase_num
        phase_num=$(printf "%02d" $((i + 1)))
        local summary_file="$session_dir/${phase_num}_${PHASES[$i]}_summary.md"
        local status
        status="$(get_phase_status "${PHASES[$i]}")"

        if [[ -f "$summary_file" ]]; then
            local content
            content=$(cat "$summary_file" 2>/dev/null | head -c 1500 || true)
            phase_summaries+=$'\n\n'"<details><summary>${PHASE_LABELS[$i]} — ${status}</summary>"$'\n\n'
            phase_summaries+="${content}"
            phase_summaries+=$'\n\n'"</details>"
        fi
    done

    # フェーズ結果テーブルを動的生成
    local phase_results=""
    for i in "${!PHASES[@]}"; do
        phase_results+="| ${PHASE_LABELS[$i]} | $(get_phase_status "${PHASES[$i]}") |"$'\n'
    done

    local summary="## 🎉 ワークフロー完了

| フェーズ | 状態 |
|----------|------|
${phase_results}"

    # 所要時間
    local elapsed_str=""
    if [[ -n "${STARTED_AT:-}" ]]; then
        local start_epoch end_epoch elapsed_sec
        start_epoch=$(date -d "$STARTED_AT" +%s 2>/dev/null || true)
        end_epoch=$(date +%s)
        if [[ -n "$start_epoch" ]]; then
            elapsed_sec=$((end_epoch - start_epoch))
            local hours=$((elapsed_sec / 3600))
            local mins=$(( (elapsed_sec % 3600) / 60 ))
            local secs=$((elapsed_sec % 60))
            if [[ $hours -gt 0 ]]; then
                elapsed_str="${hours}時間${mins}分${secs}秒"
            elif [[ $mins -gt 0 ]]; then
                elapsed_str="${mins}分${secs}秒"
            else
                elapsed_str="${secs}秒"
            fi
        fi
    fi

    summary+=$'\n'"| 項目 | 値 |"
    summary+=$'\n'"|----|-----|"
    summary+=$'\n'"| **開始時刻** | ${STARTED_AT:-不明} |"
    summary+=$'\n'"| **完了時刻** | $(date -Iseconds) |"
    if [[ -n "$elapsed_str" ]]; then
        summary+=$'\n'"| **所要時間** | ${elapsed_str} |"
    fi

    local workflow_stats
    workflow_stats="$(aggregate_workflow_stats)"
    if [[ -n "$workflow_stats" ]]; then
        summary+=$'\n\n'"$workflow_stats"
    fi

    if [[ -n "$phase_summaries" ]]; then
        summary+=$'\n\n'"### 各フェーズの詳細"
        summary+="$phase_summaries"
    fi

    post_issue_comment "$summary"
}

# ─── PR 作成 ───────────────────────────────────────────────────────

create_pull_request() {
    local workflow_branch="${WORKFLOW_BRANCH:-}"
    local original_branch="${ORIGINAL_BRANCH:-}"

    # フォールバック: WORKFLOW_BRANCH が空 or 実際の git ブランチと異なる場合、
    # 現在の git ブランチを使用する
    local actual_branch
    actual_branch="$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "")"
    if [[ -n "$actual_branch" ]]; then
        if [[ -z "$workflow_branch" || "$workflow_branch" != "$actual_branch" ]]; then
            if [[ -n "$workflow_branch" && "$workflow_branch" != "$actual_branch" ]]; then
                log_warn "WORKFLOW_BRANCH ($workflow_branch) と実際のブランチ ($actual_branch) が異なります → 実際のブランチを使用"
            fi
            workflow_branch="$actual_branch"
        fi
    fi

    if [[ -z "$workflow_branch" || -z "$original_branch" ]]; then
        log_info "ブランチ情報がないため PR 作成をスキップ"
        return
    fi

    if [[ "$workflow_branch" == "$original_branch" ]]; then
        log_warn "作業ブランチとベースブランチが同じです ($workflow_branch)。PR 作成をスキップ"
        echo -e "  ${DIM}手動で: gh pr create --base main --head $workflow_branch${NC}"
        return
    fi

    if ! command -v gh &>/dev/null; then
        log_warn "gh CLI が見つからないため PR 作成をスキップ"
        return
    fi

    # ─── push/PR 前の確認 ──────────────────────────────────────────
    echo ""
    separator
    echo -e "  ${BOLD}${YELLOW}⚠️  push / PR 作成前の確認${NC}"
    echo ""
    echo -e "  ${BOLD}ブランチ:${NC}  $workflow_branch → $original_branch"
    echo -e "  ${BOLD}変更状況:${NC}"
    (cd "$PROJECT_ROOT" && git --no-pager log --oneline "${original_branch}..${workflow_branch}" 2>/dev/null | head -20 | sed 's/^/    /')
    echo ""
    echo -e "  ${BOLD}差分統計:${NC}"
    (cd "$PROJECT_ROOT" && git --no-pager diff --stat "${original_branch}..${workflow_branch}" 2>/dev/null | tail -5 | sed 's/^/    /')
    echo ""
    separator
    echo ""
    echo -e "  ${BOLD}選択してください:${NC}"
    echo -e "    ${GREEN}y${NC}) push して PR を作成する"
    echo -e "    ${YELLOW}p${NC}) push のみ（PR は作らない）"
    echo -e "    ${RED}n${NC}) push も PR もしない（後で手動で行う）"
    echo ""
    local answer=""
    auto_default_read answer "" "  ${BOLD}[y/p/N]: ${NC}"
    case "$answer" in
        [Yy])
            ;;
        [Pp])
            echo ""
            log_info "リモートに push します..."
            (cd "$PROJECT_ROOT" && git push -u origin "$workflow_branch" 2>/dev/null) || {
                log_error "push に失敗しました。手動で push してください。"
                return
            }
            log_ok "push 完了: $workflow_branch (PR はスキップ)"
            return
            ;;
        *)
            log_info "push / PR 作成をスキップしました"
            echo -e "  ${DIM}後で手動で実行:${NC}"
            echo -e "    git push -u origin $workflow_branch"
            echo -e "    gh pr create --base $original_branch --head $workflow_branch"
            return
            ;;
    esac

    echo ""
    log_info "リモートに push します..."
    (cd "$PROJECT_ROOT" && git push -u origin "$workflow_branch" 2>/dev/null) || {
        log_error "push に失敗しました。手動で push してください。"
        return
    }
    log_ok "push 完了: $workflow_branch"

    # PR タイトル・本文
    local pr_title=""
    local pr_body=""
    local issue_ref=""

    if [[ -n "${ISSUE_NUMBER:-}" ]]; then
        pr_title="Issue #${ISSUE_NUMBER}: $(echo "$DESCRIPTION" | head -1 | sed "s/^Issue #${ISSUE_NUMBER}: //")"
        issue_ref="Closes #${ISSUE_NUMBER}"
    else
        pr_title="$(echo "$DESCRIPTION" | head -1)"
    fi

    local session_dir
    session_dir="$(get_session_dir)"

    # ─── 概要セクション ───────────────────────────────────────────
    pr_body="## 概要"$'\n\n'
    pr_body+="${DESCRIPTION}"$'\n'

    # ─── 変更内容セクション（Coder サマリーから抽出）──────────────
    pr_body+=$'\n'"## 変更内容"$'\n'
    local coder_summary=""
    for i in "${!PHASES[@]}"; do
        local phase="${PHASES[$i]}"
        if [[ "$phase" == "coder" ]]; then
            local phase_num
            phase_num=$(printf "%02d" $((i + 1)))
            local summary_file="$session_dir/${phase_num}_${phase}_summary.md"
            if [[ -f "$summary_file" ]]; then
                # 「実施内容」セクションを抽出
                coder_summary=$(sed -n '/^### 実施内容/,/^### /{ /^### 実施内容/d; /^### /d; p; }' "$summary_file" 2>/dev/null | head -c 1500 || true)
            fi
        fi
    done
    if [[ -n "$coder_summary" ]]; then
        pr_body+=$'\n'"$coder_summary"
    else
        pr_body+=$'\n'"_Coder サマリーなし_"$'\n'
    fi

    # ─── 変更ファイル（diff stat）─────────────────────────────────
    local diff_stat
    diff_stat=$(cd "$PROJECT_ROOT" && git --no-pager diff --stat "${original_branch}..${workflow_branch}" 2>/dev/null || true)
    if [[ -n "$diff_stat" ]]; then
        pr_body+=$'\n'"<details><summary>変更ファイル</summary>"$'\n\n'
        pr_body+='```'$'\n'"${diff_stat}"$'\n''```'
        pr_body+=$'\n\n'"</details>"$'\n'
    fi

    # ─── テストセクション（Tester サマリーから抽出）───────────────
    pr_body+=$'\n'"## テスト"$'\n'
    local tester_summary=""
    for i in "${!PHASES[@]}"; do
        local phase="${PHASES[$i]}"
        if [[ "$phase" == "tester" ]]; then
            local phase_num
            phase_num=$(printf "%02d" $((i + 1)))
            local summary_file="$session_dir/${phase_num}_${phase}_summary.md"
            if [[ -f "$summary_file" ]]; then
                tester_summary=$(sed -n '/^### 実施内容/,/^### /{ /^### 実施内容/d; /^### /d; p; }' "$summary_file" 2>/dev/null | head -c 1000 || true)
                # 結果セクションも追加
                local tester_result
                tester_result=$(sed -n '/^### 結果/,/^### \|^$/{ /^### 結果/d; /^### /d; p; }' "$summary_file" 2>/dev/null | head -c 500 || true)
                [[ -n "$tester_result" ]] && tester_summary+=$'\n'"$tester_result"
            fi
        fi
    done
    if [[ -n "$tester_summary" ]]; then
        pr_body+=$'\n'"$tester_summary"
    else
        pr_body+=$'\n'"_Tester サマリーなし_"$'\n'
    fi

    # ─── フェーズ結果テーブル（折りたたみ）────────────────────────
    local phase_results=""
    for i in "${!PHASES[@]}"; do
        phase_results+="| ${PHASE_LABELS[$i]} | $(get_phase_status "${PHASES[$i]}") |"$'\n'
    done

    pr_body+=$'\n'"<details><summary>📊 ワークフロー フェーズ結果</summary>"$'\n\n'
    pr_body+="| フェーズ | 状態 |"$'\n'
    pr_body+="|----------|------|"$'\n'
    pr_body+="${phase_results}"
    pr_body+=$'\n'"</details>"$'\n'

    # ─── Copilot 統計（折りたたみ）────────────────────────────────
    local workflow_stats
    workflow_stats="$(aggregate_workflow_stats)"
    if [[ -n "$workflow_stats" ]]; then
        pr_body+=$'\n'"<details><summary>📊 Copilot 使用統計</summary>"$'\n\n'
        pr_body+="${workflow_stats}"
        pr_body+=$'\n\n'"</details>"$'\n'
    fi

    # ─── 関連 Issue ───────────────────────────────────────────────
    if [[ -n "$issue_ref" ]]; then
        pr_body+=$'\n'"${issue_ref}"
    fi

    echo ""
    log_info "PR を作成します: $workflow_branch → $original_branch"

    local pr_url
    pr_url=$(cd "$PROJECT_ROOT" && gh pr create \
        --base "$original_branch" \
        --head "$workflow_branch" \
        --title "$pr_title" \
        --body "$pr_body" 2>/dev/null) || {
        log_error "PR 作成に失敗しました。手動で作成してください。"
        return
    }

    log_ok "PR 作成完了: $pr_url"

    if [[ -n "${ISSUE_NUMBER:-}" && -n "$pr_url" ]]; then
        post_issue_comment "### 🔀 PR 作成

PR を作成しました: $pr_url
- **ブランチ**: \`$workflow_branch\` → \`$original_branch\`"
    fi
}

# ─── ブランチクリーンアップ ─────────────────────────────────────────

cleanup_branch() {
    local workflow_branch="${WORKFLOW_BRANCH:-}"
    local original_branch="${ORIGINAL_BRANCH:-}"

    if [[ -z "$workflow_branch" || -z "$original_branch" ]]; then
        return
    fi

    local current_branch
    current_branch="$(cd "$PROJECT_ROOT" && git branch --show-current 2>/dev/null || echo "")"

    if [[ "$current_branch" != "$workflow_branch" ]]; then
        return
    fi

    echo ""
    echo -e "  ${BOLD}ブランチ:${NC}"
    echo -e "    現在:   $workflow_branch"
    echo -e "    戻り先: $original_branch"
    echo ""

    local changes
    changes="$(cd "$PROJECT_ROOT" && git status --short 2>/dev/null | wc -l)"
    if [[ "$changes" -gt 0 ]]; then
        echo -e "  ${YELLOW}⚠️  未コミットの変更が ${changes} ファイルあります${NC}"
    fi

    local answer=""
    auto_default_read answer "" "  ブランチ ${BOLD}${workflow_branch}${NC} を削除して ${BOLD}${original_branch}${NC} に戻りますか？ ${BOLD}[y/N]: ${NC}"
    if [[ "$answer" =~ ^[Yy] ]]; then
        if [[ "$changes" -gt 0 ]]; then
            local discard=""
            auto_default_read discard "" "  未コミットの変更も破棄しますか？ ${BOLD}[y/N]: ${NC}"
            if [[ ! "$discard" =~ ^[Yy] ]]; then
                log_warn "変更が残っているためブランチ削除をスキップしました"
                return
            fi
            (cd "$PROJECT_ROOT" && git checkout -- . && git clean -fd) 2>/dev/null || true
        fi

        (cd "$PROJECT_ROOT" && git checkout "$original_branch" 2>/dev/null) || {
            log_error "ブランチ $original_branch への切り替えに失敗しました"
            return
        }
        (cd "$PROJECT_ROOT" && git branch -D "$workflow_branch" 2>/dev/null) || {
            log_error "ブランチ $workflow_branch の削除に失敗しました"
            return
        }
        log_ok "ブランチ削除: $workflow_branch → $original_branch に戻りました"
    fi
}
