#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# copilot.sh — Copilot CLI 実行・統計情報管理
# ═══════════════════════════════════════════════════════════════════
[[ -n "${_LIB_COPILOT_LOADED:-}" ]] && return
_LIB_COPILOT_LOADED=1

# ─── モデル別コンテキストウィンドウサイズ（maxInputTokens） ────────
# model_context.json から読み込み。VS Code の LanguageModelChat API の
# maxInputTokens 値を反映。更新方法は scripts/update_model_context.js 参照。
#
# JSON ファイルのパス（WORKFLOW_DIR が未設定の場合はスクリプトの位置から解決）
_MODEL_CONTEXT_JSON="${WORKFLOW_DIR:-.github/ai-workflow}/model_context.json"

declare -A MODEL_CONTEXT_WINDOW

_load_model_context() {
    if [[ -f "$_MODEL_CONTEXT_JSON" ]] && command -v jq &>/dev/null; then
        while IFS=$'\t' read -r model tokens; do
            [[ -n "$model" && -n "$tokens" ]] && MODEL_CONTEXT_WINDOW["$model"]="$tokens"
        done < <(jq -r '.models // {} | to_entries[] | [.key, (.value | tostring)] | @tsv' "$_MODEL_CONTEXT_JSON" 2>/dev/null)
    fi

    # JSON が無い or 空の場合のフォールバック
    if [[ ${#MODEL_CONTEXT_WINDOW[@]} -eq 0 ]]; then
        MODEL_CONTEXT_WINDOW=(
            ["claude-opus-4.6"]=128000
            ["claude-sonnet-4"]=128000
            ["claude-haiku-4.5"]=128000
            ["gpt-4o"]=128000
            ["gpt-4.1"]=1047576
            ["o3"]=200000
            ["o4-mini"]=200000
            ["gemini-2.5-pro"]=109000
        )
    fi
}
_load_model_context

# コンテキストウィンドウサイズを取得（未定義モデルは 128000 をデフォルト）
get_model_context_window() {
    local model="$1"
    echo "${MODEL_CONTEXT_WINDOW[$model]:-128000}"
}

# ─── 共通 Copilot CLI ツールリスト ─────────────────────────────────
# 全フェーズ共通のツール（読み取り系 + git 読み取り）
COMMON_COPILOT_TOOLS=(
    "read"
    "shell(grep:*)"
    "shell(find:*)"
    "shell(cat:*)"
    "shell(ls:*)"
    "shell(head:*)"
    "shell(tail:*)"
    "shell(wc:*)"
    "shell(sed:*)"
    "shell(awk:*)"
    "shell(diff:*)"
    "shell(which:*)"
    "shell(cd:*)"
    "shell(xargs:*)"
    "shell(python3:*)"
    "shell(echo:*)"
    "shell(basename:*)"
    "shell(dirname:*)"
    "shell(sort:*)"
    "shell(uniq:*)"
    "shell(cut:*)"
    "shell(tr:*)"
    "shell(stat:*)"
    "shell(touch:*)"
    "shell(readlink:*)"
    "shell(realpath:*)"
    "shell(test:*)"
    "shell([:*)"
    "shell(pwd:*)"
    "shell(mkdir:*)"
    "shell(bash:*)"
    "shell(git status:*)"
    "shell(git diff:*)"
    "shell(git log:*)"
    "shell(git show:*)"
    "shell(git --no-pager:*)"
)

COMMON_DENY_TOOLS=(
    "shell(git push:*)"
)

# ─── Copilot CLI 統計情報抽出 ──────────────────────────────────────
extract_copilot_stats() {
    local cli_log="$1"
    local stats_file="$2"

    if [[ ! -f "$cli_log" ]]; then
        return
    fi

    sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' -e 's/\r//g' "$cli_log" \
        | grep -A 20 'Total usage est:' \
        | head -20 \
        > "$stats_file" 2>/dev/null || true

    if [[ ! -s "$stats_file" ]]; then
        rm -f "$stats_file"
    fi
}

get_phase_stats() {
    local phase_name="$1"
    local phase_index="$2"
    local session_dir
    session_dir="$(get_session_dir)"
    local phase_num
    phase_num=$(printf "%02d" $((phase_index + 1)))
    local stats_file="$session_dir/${phase_num}_${phase_name}_stats.txt"

    if [[ -f "$stats_file" ]]; then
        cat "$stats_file"
    fi
}

# ─── 時間・トークン変換ユーティリティ ──────────────────────────────
parse_time_to_seconds() {
    local time_str="$1"
    local total=0

    local mins
    mins=$(echo "$time_str" | grep -oP '[0-9.]+(?=m)' | head -1 || true)
    if [[ -n "$mins" ]]; then
        total=$(awk "BEGIN { printf \"%.3f\", $total + $mins * 60 }")
    fi

    local secs
    secs=$(echo "$time_str" | grep -oP '[0-9.]+(?=s)' | head -1 || true)
    if [[ -n "$secs" ]]; then
        total=$(awk "BEGIN { printf \"%.3f\", $total + $secs }")
    fi

    echo "$total"
}

format_seconds() {
    local total="$1"
    if [[ -z "$total" || "$total" == "0" || "$total" == "0.000" ]]; then
        echo "-"
        return
    fi

    local mins secs
    mins=$(awk "BEGIN { printf \"%d\", int($total / 60) }")
    secs=$(awk "BEGIN { printf \"%.3f\", $total - $mins * 60 }")

    if [[ "$mins" -gt 0 ]]; then
        printf "%dm %ss" "$mins" "$secs"
    else
        printf "%ss" "$secs"
    fi
}

format_token_count() {
    local count="$1"
    if [[ -z "$count" || "$count" == "0" ]]; then
        echo "0"
        return
    fi

    awk "BEGIN {
        v = $count + 0
        if (v >= 1000000) printf \"%.1fm\", v / 1000000
        else if (v >= 1000) printf \"%.1fk\", v / 1000
        else printf \"%d\", v
    }"
}

parse_token_value() {
    local val="$1"
    if [[ -z "$val" ]]; then
        echo 0
        return
    fi
    echo "$val" | awk '{
        v = $1
        if (v ~ /m$/) { sub(/m$/, "", v); printf "%.0f", v * 1000000 }
        else if (v ~ /k$/) { sub(/k$/, "", v); printf "%.0f", v * 1000 }
        else printf "%.0f", v
    }'
}

# ─── フェーズ別コンテキスト消費量算出 ──────────────────────────────
# stats.txt からフェーズごとのコンテキスト消費量（tokens in）を抽出
# 主モデル（COPILOT_MODEL）のみを対象とする。haiku 等の補助モデルは除外。
get_phase_context_usage() {
    local stats_file="$1"
    local target_model="${2:-$COPILOT_MODEL}"
    if [[ ! -f "$stats_file" ]]; then
        echo "0"
        return
    fi

    local max_tokens=0
    while IFS= read -r model_line; do
        # 対象モデルでフィルタリング（指定モデル名を含む行のみ処理）
        local mname
        mname=$(echo "$model_line" | awk '{print $1}')
        [[ -z "$mname" ]] && continue
        # target_model が指定されている場合、一致する行のみ処理
        if [[ -n "$target_model" && "$mname" != "$target_model" ]]; then
            continue
        fi

        local tin
        tin=$(echo "$model_line" | grep -oP '[0-9.]+[km]?(?=\s+in)' || true)
        if [[ -n "$tin" ]]; then
            local tin_val
            tin_val=$(parse_token_value "$tin")
            if [[ "$tin_val" -gt "$max_tokens" ]]; then
                max_tokens="$tin_val"
            fi
        fi
    done < <(sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' -e 's/\r//g' "$stats_file" | grep -E '^\s+(claude|gpt|o[0-9]|gemini)' 2>/dev/null || true)

    echo "$max_tokens"
}

# ピーク推定: 最終リクエストのコンテキストサイズを推定
# 計算式: total_in - cached（プロンプトキャッシングにより最終リクエストの
# 入力 ≈ 全ターンの fresh トークン合計）
get_phase_peak_context() {
    local stats_file="$1"
    local target_model="${2:-$COPILOT_MODEL}"
    if [[ ! -f "$stats_file" ]]; then
        echo "0"
        return
    fi

    local total_in=0
    local total_cached=0
    while IFS= read -r model_line; do
        local mname
        mname=$(echo "$model_line" | awk '{print $1}')
        [[ -z "$mname" ]] && continue
        if [[ -n "$target_model" && "$mname" != "$target_model" ]]; then
            continue
        fi

        local tin tcached
        tin=$(echo "$model_line" | grep -oP '[0-9.]+[km]?(?=\s+in)' || true)
        tcached=$(echo "$model_line" | grep -oP '[0-9.]+[km]?(?=\s+cached)' || true)
        if [[ -n "$tin" ]]; then
            total_in=$(parse_token_value "$tin")
        fi
        if [[ -n "$tcached" ]]; then
            total_cached=$(parse_token_value "$tcached")
        fi
    done < <(sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' -e 's/\r//g' "$stats_file" | grep -E '^\s+(claude|gpt|o[0-9]|gemini)' 2>/dev/null || true)

    local peak=$((total_in - total_cached))
    [[ "$peak" -lt 0 ]] && peak=0
    echo "$peak"
}

# コンテキスト消費量のフォーマット（Markdown 用）
# ピーク推定値を主指標とし、累積値を参考表示
format_context_usage() {
    local tokens_in="$1"        # 累積
    local peak="${2:-0}"        # ピーク推定
    local model="${3:-$COPILOT_MODEL}"

    if [[ -z "$tokens_in" || "$tokens_in" == "0" ]]; then
        echo "-"
        return
    fi

    local context_window
    context_window=$(get_model_context_window "$model")

    # ピーク推定が利用可能ならそれを主指標に
    if [[ -n "$peak" && "$peak" != "0" ]]; then
        local peak_f peak_pct
        peak_f=$(format_token_count "$peak")
        peak_pct=$(awk "BEGIN { printf \"%.0f\", ($peak / $context_window) * 100 }")
        local cum_f
        cum_f=$(format_token_count "$tokens_in")

        if [[ "$peak" -gt "$context_window" ]]; then
            echo "🔴 **${peak_f} (${peak_pct}%)** [累積${cum_f}]"
        elif [[ "$peak_pct" -ge 80 ]]; then
            echo "🟡 ${peak_f} (${peak_pct}%) [累積${cum_f}]"
        else
            echo "${peak_f} (${peak_pct}%) [累積${cum_f}]"
        fi
    else
        # ピーク推定が無い場合は累積のみ表示
        local formatted pct
        formatted=$(format_token_count "$tokens_in")
        pct=$(awk "BEGIN { printf \"%.0f\", ($tokens_in / $context_window) * 100 }")
        echo "${formatted} (${pct}%)"
    fi
}

# ターミナル用: ANSIカラーでコンテキスト消費量を表示
format_context_usage_terminal() {
    local tokens_in="$1"        # 累積
    local peak="${2:-0}"        # ピーク推定
    local model="${3:-$COPILOT_MODEL}"

    if [[ -z "$tokens_in" || "$tokens_in" == "0" ]]; then
        echo "-"
        return
    fi

    local context_window
    context_window=$(get_model_context_window "$model")
    local context_formatted
    context_formatted=$(format_token_count "$context_window")

    if [[ -n "$peak" && "$peak" != "0" ]]; then
        local peak_f peak_pct cum_f
        peak_f=$(format_token_count "$peak")
        peak_pct=$(awk "BEGIN { printf \"%.0f\", ($peak / $context_window) * 100 }")
        cum_f=$(format_token_count "$tokens_in")

        if [[ "$peak" -gt "$context_window" ]]; then
            echo -e "${RED}Peak ${peak_f} / ${context_formatted} (${peak_pct}%) ⚠ OVER${NC}  [累積 ${cum_f}]"
        elif [[ "$peak_pct" -ge 80 ]]; then
            echo -e "${YELLOW}Peak ${peak_f} / ${context_formatted} (${peak_pct}%)${NC}  [累積 ${cum_f}]"
        else
            echo "Peak ${peak_f} / ${context_formatted} (${peak_pct}%)  [累積 ${cum_f}]"
        fi
    else
        local formatted pct
        formatted=$(format_token_count "$tokens_in")
        pct=$(awk "BEGIN { printf \"%.0f\", ($tokens_in / $context_window) * 100 }")
        echo "${formatted} / ${context_formatted} (${pct}%)"
    fi
}

# ─── 全フェーズ統計集約 ────────────────────────────────────────────
aggregate_workflow_stats() {
    local session_dir
    session_dir="$(get_session_dir)"

    local total_premium=0
    local total_code_add=0
    local total_code_del=0
    local total_api_seconds=0
    local total_session_seconds=0
    local phase_stats_table=""
    local has_stats=false

    local model_tmp
    model_tmp="$(mktemp /tmp/copilot_model_stats_XXXXXX)"

    for i in "${!PHASES[@]}"; do
        local phase="${PHASES[$i]}"
        local phase_num
        phase_num=$(printf "%02d" $((i + 1)))
        local stats_file="$session_dir/${phase_num}_${phase}_stats.txt"

        if [[ ! -f "$stats_file" ]]; then
            continue
        fi
        has_stats=true

        local premium
        premium=$(grep -o '[0-9]\+ Premium requests' "$stats_file" 2>/dev/null | head -1 | grep -o '[0-9]\+' || true)
        if [[ -n "$premium" ]]; then
            total_premium=$((total_premium + premium))
        fi

        local code_changes add del
        code_changes=$(grep 'Total code changes:' "$stats_file" 2>/dev/null || true)
        add=""; del=""
        if [[ -n "$code_changes" ]]; then
            add=$(echo "$code_changes" | grep -o '+[0-9]\+' | grep -o '[0-9]\+' || true)
            del=$(echo "$code_changes" | grep -o '\-[0-9]\+' | grep -o '[0-9]\+' || true)
            [[ -n "$add" ]] && total_code_add=$((total_code_add + add))
            [[ -n "$del" ]] && total_code_del=$((total_code_del + del))
        fi

        local api_time api_secs
        api_time=$(grep 'API time spent:' "$stats_file" 2>/dev/null | head -1 | sed 's/.*API time spent:\s*//' | xargs || true)
        if [[ -n "$api_time" ]]; then
            api_secs=$(parse_time_to_seconds "$api_time")
            total_api_seconds=$(awk "BEGIN { printf \"%.3f\", $total_api_seconds + $api_secs }")
        fi

        local session_time session_secs
        session_time=$(grep 'Total session time:' "$stats_file" 2>/dev/null | head -1 | sed 's/.*Total session time:\s*//' | xargs || true)
        if [[ -n "$session_time" ]]; then
            session_secs=$(parse_time_to_seconds "$session_time")
            total_session_seconds=$(awk "BEGIN { printf \"%.3f\", $total_session_seconds + $session_secs }")
        fi

        while IFS= read -r model_line; do
            local mname tin tout tcached mprem
            mname=$(echo "$model_line" | awk '{print $1}')
            [[ -z "$mname" ]] && continue

            tin=$(echo "$model_line" | grep -oP '[0-9.]+[km]?(?=\s+in)' || true)
            tout=$(echo "$model_line" | grep -oP '[0-9.]+[km]?(?=\s+out)' || true)
            tcached=$(echo "$model_line" | grep -oP '[0-9.]+[km]?(?=\s+cached)' || true)
            mprem=$(echo "$model_line" | grep -oP 'Est\.\s*\K[0-9]+' || true)

            echo -e "${mname}\t$(parse_token_value "$tin")\t$(parse_token_value "$tout")\t$(parse_token_value "$tcached")\t${mprem:-0}" >> "$model_tmp"
        done < <(sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' -e 's/\r//g' "$stats_file" | grep -E '^\s+(claude|gpt|o[0-9]|gemini)' 2>/dev/null || true)

        # コンテキスト消費量（全モデル: 累積 + ピーク推定）
        local ctx_display=""
        while IFS= read -r model_line; do
            local m_name
            m_name=$(echo "$model_line" | awk '{print $1}')
            [[ -z "$m_name" ]] && continue
            local m_ctx m_peak
            m_ctx=$(get_phase_context_usage "$stats_file" "$m_name")
            m_peak=$(get_phase_peak_context "$stats_file" "$m_name")
            if [[ -n "$m_ctx" && "$m_ctx" != "0" ]]; then
                local m_cw m_peak_f m_peak_pct m_cum_f
                m_cw=$(get_model_context_window "$m_name")
                m_peak_f=$(format_token_count "$m_peak")
                m_peak_pct=$(awk "BEGIN { printf \"%.0f\", ($m_peak / $m_cw) * 100 }")
                m_cum_f=$(format_token_count "$m_ctx")
                [[ -n "$ctx_display" ]] && ctx_display+="<br>"
                local indicator=""
                if [[ "$m_peak" -gt "$m_cw" ]]; then
                    indicator="🔴 "
                elif [[ "$m_peak_pct" -ge 80 ]]; then
                    indicator="🟡 "
                fi
                ctx_display+="${indicator}\`${m_name}\` Peak ${m_peak_f}(${m_peak_pct}%) [累積${m_cum_f}]"
            fi
        done < <(sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' -e 's/\r//g' "$stats_file" | grep -E '^\s+(claude|gpt|o[0-9]|gemini)' 2>/dev/null || true)
        [[ -z "$ctx_display" ]] && ctx_display="-"

        phase_stats_table+="| ${PHASE_LABELS[$i]} | ${premium:-0} | ${api_time:--} | +${add:-0} -${del:-0} | ${ctx_display} |"$'\n'
    done

    if [[ "$has_stats" != "true" ]]; then
        rm -f "$model_tmp"
        echo ""
        return
    fi

    local total_api_formatted total_session_formatted
    total_api_formatted=$(format_seconds "$total_api_seconds")
    total_session_formatted=$(format_seconds "$total_session_seconds")

    local model_breakdown=""
    if [[ -s "$model_tmp" ]]; then
        model_breakdown=$(awk -F'\t' '
        {
            name=$1; tin[name]+=$2; tout[name]+=$3; tcached[name]+=$4; prem[name]+=$5
        }
        END {
            for (name in tin) {
                printf "%s\t%d\t%d\t%d\t%d\n", name, tin[name], tout[name], tcached[name], prem[name]
            }
        }' "$model_tmp" | sort | while IFS=$'\t' read -r mname tin tout tcached mprem; do
            local tin_f tout_f tcached_f peak_val peak_f cw peak_pct indicator
            tin_f=$(format_token_count "$tin")
            tout_f=$(format_token_count "$tout")
            tcached_f=$(format_token_count "$tcached")
            peak_val=$((tin - tcached))
            [[ "$peak_val" -lt 0 ]] && peak_val=0
            peak_f=$(format_token_count "$peak_val")
            cw=$(get_model_context_window "$mname")
            peak_pct=$(awk "BEGIN { printf \"%.0f\", ($peak_val / $cw) * 100 }")
            indicator=""
            if [[ "$peak_val" -gt "$cw" ]]; then
                indicator="🔴 "
            elif [[ "$peak_pct" -ge 80 ]]; then
                indicator="🟡 "
            fi
            echo "| \`${mname}\` | ${tin_f} | ${tout_f} | ${tcached_f} | ${indicator}${peak_f} (${peak_pct}%) | Est. ${mprem} |"
        done)
    fi
    rm -f "$model_tmp"

    cat <<EOF
### 📊 Copilot 使用状況

| 項目 | 値 |
|------|-----|
| **Total Premium Requests** | ${total_premium} |
| **Total API Time** | ${total_api_formatted} |
| **Total Session Time** | ${total_session_formatted} |
| **Total Code Changes** | +${total_code_add} -${total_code_del} |

| **Context Window** | ${COPILOT_MODEL}: $(format_token_count "$(get_model_context_window "$COPILOT_MODEL")") |

#### フェーズ別内訳

| フェーズ | Premium Requests | API Time | Code Changes | Context 消費量 |
|----------|:---------------:|:--------:|:------------:|:--------------:|
${phase_stats_table}| **合計** | **${total_premium}** | **${total_api_formatted}** | **+${total_code_add} -${total_code_del}** | |
EOF

    if [[ -n "$model_breakdown" ]]; then
        cat <<EOF

#### モデル別内訳

| Model | Tokens In | Tokens Out | Cached | Peak (Context%) | Est. Premium |
|-------|:---------:|:----------:|:------:|:---------------:|:------------:|
${model_breakdown}
EOF
    fi
}

# ─── Copilot CLI フェーズ実行 ──────────────────────────────────────
run_copilot_phase() {
    local phase="$1"
    local phase_index="$2"
    local session_dir
    session_dir="$(get_session_dir)"

    local phase_num
    phase_num=$(printf "%02d" $((phase_index + 1)))
    local output_file="$session_dir/${phase_num}_${phase}_output.md"
    local agent_file="$AGENTS_DIR/${PHASE_FILES[$phase_index]}"
    local prompt
    prompt="$(build_phase_prompt "$phase" "$phase_index")"

    local prompt_file="$session_dir/${phase_num}_${phase}_prompt.md"
    echo "$prompt" > "$prompt_file"

    separator
    log_phase "${PHASE_COLORS[$phase_index]}" "${PHASE_LABELS[$phase_index]} フェーズを開始"
    separator
    echo ""
    echo -e "  ${DIM}エージェント定義: ${agent_file}${NC}"
    echo -e "  ${DIM}プロンプト:      ${prompt_file}${NC}"
    echo -e "  ${DIM}出力先:          ${output_file}${NC}"
    echo ""

    # ─── Copilot CLI 引数構築 ──────────────────────────────────────
    local -a copilot_args=(
        "--model" "$COPILOT_MODEL"
        "--add-dir" "$PROJECT_ROOT"
    )

    # 共通ツール
    for tool in "${COMMON_COPILOT_TOOLS[@]}"; do
        copilot_args+=("--allow-tool" "$tool")
    done

    # 共通拒否ツール
    for tool in "${COMMON_DENY_TOOLS[@]}"; do
        copilot_args+=("--deny-tool" "$tool")
    done

    # フェーズ別の組み込み追加ツール
    case "$phase" in
        coder)
            copilot_args+=("--allow-tool" "write" "--allow-tool" "edit")
            copilot_args+=("--allow-tool" "shell(chmod:*)")
            ;;
        tester)
            copilot_args+=("--allow-tool" "write")
            ;;
        planner|architect|designer)
            copilot_args+=("--allow-tool" "write")
            ;;
        reviewer)
            copilot_args+=("--allow-tool" "write")
            copilot_args+=("--allow-tool" "shell(gh issue:*)" "--allow-tool" "shell(gh:*)")
            ;;
        *)
            # カスタムフェーズ: 読み取り + 書き込み
            copilot_args+=("--allow-tool" "write")
            ;;
    esac

    # プロジェクト固有の追加ツール（config から）
    while IFS= read -r tool; do
        [[ -n "$tool" ]] && copilot_args+=("--allow-tool" "$tool")
    done < <(get_phase_extra_tools "$phase")

    # 出力保存
    copilot_args+=("--share=${output_file}")

    # プロンプト
    copilot_args+=("-p" "Read the task instructions from file: ${prompt_file} — Follow ALL instructions in that file.")

    echo -e "  ${BOLD}Copilot CLI を起動します...${NC}"
    echo -e "  ${DIM}(タスク完了後に自動終了します / Ctrl+C で中断)${NC}"
    echo -e "  ${DIM}(許可リスト外のコマンドは実行前に確認プロンプトが出ます)${NC}"
    echo ""

    local cli_log="$session_dir/${phase_num}_${phase}_cli.log"
    local stats_file="$session_dir/${phase_num}_${phase}_stats.txt"

    (cd "$PROJECT_ROOT" && gh copilot -- "${copilot_args[@]}") 2> >(tee "$cli_log" >&2) || true

    extract_copilot_stats "$cli_log" "$stats_file"

    # コンテキスト消費量をターミナルに表示（全モデル）
    if [[ -f "$stats_file" ]]; then
        while IFS= read -r model_line; do
            local m_name
            m_name=$(echo "$model_line" | awk '{print $1}')
            [[ -z "$m_name" ]] && continue
            local ctx_usage ctx_peak
            ctx_usage=$(get_phase_context_usage "$stats_file" "$m_name")
            ctx_peak=$(get_phase_peak_context "$stats_file" "$m_name")
            if [[ -n "$ctx_usage" && "$ctx_usage" != "0" ]]; then
                local ctx_terminal
                ctx_terminal=$(format_context_usage_terminal "$ctx_usage" "$ctx_peak" "$m_name")
                echo -e "  ${BOLD}Context [${m_name}]:${NC} $ctx_terminal"
            fi
        done < <(sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' -e 's/\r//g' "$stats_file" | grep -E '^\s+(claude|gpt|o[0-9]|gemini)' 2>/dev/null || true)
    fi

    echo ""

    # 出力ファイルの確認
    if [[ -f "$output_file" ]]; then
        log_ok "出力を保存しました: $output_file"
    else
        local default_share
        default_share="$(ls -t "$PROJECT_ROOT"/copilot-session-*.md 2>/dev/null | head -1 || true)"
        if [[ -n "$default_share" ]]; then
            mv "$default_share" "$output_file"
            log_ok "出力を保存しました（デフォルトパスから移動）: $output_file"
        else
            log_warn "出力ファイルが見つかりません（Copilot CLI が /exit で正常終了しなかった可能性があります）"
            log_info "手動で次のフェーズに進めます: agent-flow.sh next"
        fi
    fi

    # フィードバック消費: 出力が正常に保存された場合のみアーカイブ
    local feedback_file="$session_dir/human_feedback.md"
    if [[ -f "$feedback_file" && -f "$output_file" ]]; then
        mv "$feedback_file" "$session_dir/human_feedback_consumed_${phase_num}_${phase}.md"
        log_info "フィードバックを消費済みにアーカイブしました"
    elif [[ -f "$feedback_file" ]]; then
        log_warn "出力ファイルが未生成のためフィードバックを保持します（リトライ時に再利用）"
    fi
}
