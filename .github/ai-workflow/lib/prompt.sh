#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════
# prompt.sh — プロンプト構築
# ═══════════════════════════════════════════════════════════════════
[[ -n "${_LIB_PROMPT_LOADED:-}" ]] && return
_LIB_PROMPT_LOADED=1

# ─── ハンドオフコンテキスト構築 ────────────────────────────────────
# 完了済みフェーズのサマリーをまとめてコンテキストを生成
# 注意: output（CLIセッションログ全体）ではなく summary を使用する
# output は数十〜数百KBになりトークンを浪費するが、summary は数十行で
# 必要な引き継ぎ情報を凝縮しているため、後続フェーズの精度・コスト両面で最適
# 引数: current_phase_index（省略可）— 指定すると自フェーズの出力を除外し
#       リトライ時のプロンプト自己再帰を防止する
build_handoff_context() {
    local current_phase_index="${1:--1}"
    local session_dir
    session_dir="$(get_session_dir)"
    local context=""

    # 初期コンテキスト
    if [[ -f "$session_dir/00_context.md" ]]; then
        context+="$(cat "$session_dir/00_context.md")"
        context+=$'\n\n'
    fi

    # 完了済みフェーズのサマリーを順に追加（output ではなく summary を使用）
    # current_phase_index と同じフェーズは除外（リトライ時の自己再帰防止）
    for i in "${!PHASES[@]}"; do
        [[ "$i" -eq "$current_phase_index" ]] && continue
        local phase="${PHASES[$i]}"
        local phase_num
        phase_num=$(printf "%02d" $((i + 1)))
        local summary_file="$session_dir/${phase_num}_${phase}_summary.md"
        if [[ -f "$summary_file" ]]; then
            context+="---"$'\n'
            context+="## ${PHASE_LABELS[$i]} サマリー"$'\n\n'
            context+="$(cat "$summary_file")"
            context+=$'\n\n'
        fi
    done

    # Planner の場合は summary がまだないため、output の先頭部分をフォールバック
    # （他フェーズでも summary が未生成の場合に備える）
    # current_phase_index と同じフェーズは除外（リトライ時の自己再帰防止）
    for i in "${!PHASES[@]}"; do
        [[ "$i" -eq "$current_phase_index" ]] && continue
        local phase="${PHASES[$i]}"
        local phase_num
        phase_num=$(printf "%02d" $((i + 1)))
        local summary_file="$session_dir/${phase_num}_${phase}_summary.md"
        local output_file="$session_dir/${phase_num}_${phase}_output.md"
        if [[ ! -f "$summary_file" && -f "$output_file" ]]; then
            context+="---"$'\n'
            context+="## ${PHASE_LABELS[$i]} の出力（サマリー未生成・先頭抜粋）"$'\n\n'
            context+="$(head -100 "$output_file")"
            context+=$'\n\n'
        fi
    done

    echo "$context"
}

# ─── フェーズプロンプト生成 ────────────────────────────────────────
build_phase_prompt() {
    local phase="$1"
    local phase_index="$2"
    local session_dir
    session_dir="$(get_session_dir)"

    local agent_file="$AGENTS_DIR/${PHASE_FILES[$phase_index]}"
    local handoff_context
    handoff_context="$(build_handoff_context "$phase_index")"

    local prompt=""

    prompt+="あなたは ${PROJECT_NAME} プロジェクトの ${PHASE_LABELS[$phase_index]} エージェントです。"$'\n\n'

    # プロジェクトガイドライン（copilot-instructions.md）を参照
    local guidelines_file="$PROJECT_ROOT/.github/copilot-instructions.md"
    if [[ -f "$guidelines_file" ]]; then
        prompt+="# プロジェクトガイドライン（必読）"$'\n'
        prompt+="以下のファイルにプロジェクト固有のビルド・デプロイ手順、アーキテクチャ、コーディング規約が記載されています。作業前に必ず確認してください:"$'\n'
        prompt+="  ${guidelines_file}"$'\n\n'
    fi

    prompt+="# タスク"$'\n'
    prompt+="$DESCRIPTION"$'\n\n'

    # Issue 本文参照
    local issue_file="$session_dir/issue_context.md"
    if [[ -f "$issue_file" ]]; then
        prompt+="# Issue 詳細"$'\n'
        prompt+="Issue の全文は以下のファイルを読んでください: ${issue_file}"$'\n\n'
    fi

    # 前フェーズのコンテキスト
    if [[ -n "$handoff_context" ]]; then
        prompt+="# 前フェーズからの引き継ぎ"$'\n'
        prompt+="$handoff_context"$'\n\n'
    fi

    # 人間からのフィードバック
    local feedback_file="$session_dir/human_feedback.md"
    if [[ -f "$feedback_file" ]]; then
        prompt+="# 🚨 人間からのフィードバック（最優先で対応すること）"$'\n'
        prompt+="$(cat "$feedback_file")"$'\n\n'
    fi

    # エージェント定義をインラインで埋め込み（ファイル参照だと読み込みが不確実なため）
    prompt+="# あなたの役割"$'\n'
    if [[ -f "$agent_file" ]]; then
        prompt+="以下のエージェント定義に従って作業してください。"$'\n\n'
        prompt+="## エージェント定義"$'\n'
        prompt+="$(cat "$agent_file")"$'\n\n'
    else
        prompt+="エージェント定義ファイルが見つかりません: ${agent_file}"$'\n'
        prompt+="一般的なベストプラクティスに従って作業してください。"$'\n\n'
    fi
    prompt+="出力は指定フォーマットに従い、次のフェーズが利用できる形式にしてください。"$'\n'
    prompt+="※ あなたの出力は自動的にセッションファイルに保存されます。ファイルへの書き込みは不要です。結果はすべて標準出力（このチャット）に出力してください。"$'\n\n'

    # サマリーファイル出力指示
    local phase_num
    phase_num=$(printf "%02d" $((phase_index + 1)))
    local summary_file="$session_dir/${phase_num}_${phase}_summary.md"
    prompt+="# 作業サマリー出力（必須）"$'\n'
    prompt+="作業完了時に、以下のファイルに実施内容のサマリーを書き出してください:"$'\n'
    prompt+="  ${summary_file}"$'\n'
    prompt+="⚠️ このサマリーは後続フェーズ（Coder/Reviewer/Tester）が参照する唯一の引き継ぎ情報です。本体出力は後続に渡りません。"$'\n'

    # フェーズ別サマリーテンプレート
    prompt+="フォーマット:"$'\n'
    prompt+='```'$'\n'
    case "$phase" in
        planner)
            prompt+='## Planner サマリー'$'\n\n'
            prompt+='### ゴール'$'\n'
            prompt+='本体出力のゴール（セクション1）をそのまま転記すること。省略禁止。'$'\n'
            prompt+='> 何を達成するか（1行）'$'\n\n'
            prompt+='### 前提'$'\n'
            prompt+='本体出力の前提（セクション2）をそのまま転記すること。省略禁止。'$'\n'
            prompt+='| 項目 | 状態 | 内容 |'$'\n'
            prompt+='|------|------|------|'$'\n'
            prompt+='| ... | 確定/仮 | ... |'$'\n\n'
            prompt+='### 実施内容'$'\n'
            prompt+='- 具体的に何を分析したか（箇条書き3〜5項目）'$'\n\n'
            prompt+='### タスク分解'$'\n'
            prompt+='本体出力のタスク分解（セクション3）をそのまま転記すること。省略禁止。'$'\n'
            prompt+='- [ ] タスク1: ...'$'\n'
            prompt+='- [ ] タスク2: ...'$'\n\n'
            prompt+='### Done条件'$'\n'
            prompt+='本体出力のDone条件（セクション4）をそのまま転記すること。省略禁止。'$'\n'
            prompt+='- [ ] 条件1'$'\n'
            prompt+='- [ ] 条件2'$'\n\n'
            prompt+='### 次フェーズへの申し送り'$'\n'
            prompt+='- 次フェーズが注意すべき点（該当なしなら「なし」）'$'\n'
            ;;
        architect)
            prompt+='## Architect サマリー'$'\n\n'
            prompt+='### 実施内容'$'\n'
            prompt+='- 具体的に何を設計・分析したか（箇条書き3〜5項目）'$'\n\n'
            prompt+='### 設計方針'$'\n'
            prompt+='本体出力の設計方針（セクション1）を転記すること。省略禁止。'$'\n'
            prompt+='1. 方針1: ...'$'\n'
            prompt+='2. 方針2: ...'$'\n\n'
            prompt+='### 影響範囲'$'\n'
            prompt+='本体出力の影響範囲（セクション3）を転記すること。省略禁止。'$'\n'
            prompt+='| 対象 | 種別 | 影響度 |'$'\n'
            prompt+='|------|------|--------|'$'\n'
            prompt+='| ... | 新規/変更/削除 | 高/中/低 |'$'\n\n'
            prompt+='### Designer への申し送り'$'\n'
            prompt+='本体出力の申し送り（セクション9）を転記すること。省略禁止。'$'\n'
            prompt+='- 次フェーズが注意すべき点'$'\n'
            ;;
        designer)
            prompt+='## Designer サマリー'$'\n\n'
            prompt+='### 実施内容'$'\n'
            prompt+='- 具体的に何を定義・設計したか（箇条書き3〜5項目）'$'\n\n'
            prompt+='### API/IF定義'$'\n'
            prompt+='本体出力のAPI/IF定義（セクション2）のシグネチャを転記すること。省略禁止。'$'\n'
            prompt+='```kotlin'$'\n'
            prompt+='// 新規/変更した関数・インターフェースのシグネチャ'$'\n'
            prompt+='```'$'\n\n'
            prompt+='### 型/データモデル定義'$'\n'
            prompt+='本体出力の型定義（セクション3）を転記すること。新規/変更がなければ「変更なし」。'$'\n\n'
            prompt+='### 実装手順（Coder への指示）'$'\n'
            prompt+='本体出力の実装手順（セクション8）を転記すること。省略禁止。'$'\n'
            prompt+='1. 手順1'$'\n'
            prompt+='2. 手順2'$'\n'
            ;;
        coder)
            prompt+='## Coder サマリー'$'\n\n'
            prompt+='### 実施内容'$'\n'
            prompt+='- 具体的に何を実装したか（箇条書き3〜5項目）'$'\n\n'
            prompt+='### 変更ファイル一覧'$'\n'
            prompt+='省略禁止。全変更ファイルを記載すること。'$'\n'
            prompt+='| ファイル | 操作 | 理由 |'$'\n'
            prompt+='|----------|------|------|'$'\n'
            prompt+='| path/to/file.kt | 新規/変更/削除 | ... |'$'\n\n'
            prompt+='### テスト結果'$'\n'
            prompt+='ビルド・テストの実行結果を記載すること。'$'\n'
            prompt+='- ビルド: ✅ or ❌'$'\n'
            prompt+='- テスト: XX/XX パス ✅ or ❌'$'\n\n'
            prompt+='### 次フェーズへの申し送り'$'\n'
            prompt+='- Tester/Reviewer が注意すべき点（該当なしなら「なし」）'$'\n'
            ;;
        tester)
            prompt+='## Tester サマリー'$'\n\n'
            prompt+='### 実施内容'$'\n'
            prompt+='- 具体的に何を検証したか（箇条書き3〜5項目）'$'\n\n'
            prompt+='### テスト実行結果'$'\n'
            prompt+='- 全テスト: XX/XX パス ✅ or ❌'$'\n'
            prompt+='- 新規テスト: XX/XX パス ✅ or ❌'$'\n\n'
            prompt+='### カバレッジ'$'\n'
            prompt+='| 対象クラス | カバレッジ | 目標 | 判定 |'$'\n'
            prompt+='|-----------|-----------|------|------|'$'\n'
            prompt+='| ClassName | XX% | XX% | ✅/❌ |'$'\n\n'
            prompt+='### テスト品質判定'$'\n'
            prompt+='- 判定: 合格 / 差し戻し'$'\n'
            prompt+='- 不足テスト（差し戻し時）: 具体的に何が不足しているか'$'\n\n'
            prompt+='### 次フェーズへの申し送り'$'\n'
            prompt+='- Reviewer が注意すべき点（該当なしなら「なし」）'$'\n'
            ;;
        reviewer)
            prompt+='## Reviewer サマリー'$'\n\n'
            prompt+='### 実施内容'$'\n'
            prompt+='- 具体的に何をレビューしたか（箇条書き3〜5項目）'$'\n\n'
            prompt+='### レビュー判定'$'\n'
            prompt+='- 判定: 承認 / 注意 / ブロック'$'\n\n'
            prompt+='### 指摘事項'$'\n'
            prompt+='| # | 重大度 | 対象ファイル | 指摘内容 | アクション |'$'\n'
            prompt+='|---|--------|-------------|----------|-----------|'$'\n'
            prompt+='| 1 | 🔴/🟠/🟡/🟢 | path/to/file.kt | ... | 差し戻し/別Issue/コメント |'$'\n\n'
            prompt+='指摘なしの場合は「指摘なし」と記載。'$'\n\n'
            prompt+='### 次フェーズへの申し送り'$'\n'
            prompt+='- ブロック時: Coder が修正すべき内容を具体的に記載'$'\n'
            ;;
        *)
            # カスタムフェーズ: 汎用テンプレート
            prompt+='## <フェーズ名> サマリー'$'\n\n'
            prompt+='### 実施内容'$'\n'
            prompt+='- 具体的に何を実施したか（箇条書き3〜5項目）'$'\n\n'
            prompt+='### 結果'$'\n'
            prompt+='- 成果物・判定結果を簡潔に記載'$'\n\n'
            prompt+='### 次フェーズへの申し送り'$'\n'
            prompt+='- 次フェーズが注意すべき点（該当なしなら「なし」）'$'\n'
            ;;
    esac
    prompt+='```'$'\n\n'

    # ─── フェーズ別の追加指示 ──────────────────────────────────────
    # Coder 以外は「コードを書くな」制約を共通付与
    local no_code_constraint=$'\n\n'"※ 重要制約: あなたは ${PHASE_LABELS[$phase_index]} です。ソースコードの実装・テストの作成・プロジェクトファイルの編集は絶対に行わないでください。"
    no_code_constraint+=$'\n'"ファイル書き込み（write ツール）はセッションディレクトリ（${session_dir}/）内のファイルにのみ使用してください。プロジェクトのソースコード・テストコード・設定ファイルへの書き込みは絶対に禁止です。分析・レビュー・計画の結果はチャットに出力し、必要に応じてセッションディレクトリに保存してください。コードブロックは提案・例示目的でのみ使用可能です。"

    # プロジェクト固有のフェーズ別指示（PHASE_EXTRA_INSTRUCTIONS_<phase> が定義されていれば追加）
    local extra_instructions_var="PHASE_EXTRA_INSTRUCTIONS_${phase}"
    local extra_instructions="${!extra_instructions_var:-}"

    case "$phase" in
        planner)
            prompt+="タスクを分解し、Done条件を定義してください。"
            # 条件付きフェーズの要否判断指示を動的に生成
            local conditional_phases=""
            for i in "${!PHASES[@]}"; do
                if [[ "${PHASE_REQUIRED[$i]}" == "conditional" ]]; then
                    conditional_phases+="${PHASES[$i]}, "
                fi
            done
            if [[ -n "$conditional_phases" ]]; then
                prompt+=" 以下のフェーズが必要かどうかも判断してください: ${conditional_phases%, }"
                prompt+=$'\n'"出力の末尾に以下の構造化メタデータ行を必ず含めてください（自動パースに使用）:"
                prompt+=$'\n'"  形式: <!-- PHASE_DECISION: phase1=VERDICT, phase2=VERDICT -->"
                prompt+=$'\n'"  VERDICT は required（必要）または skip（不要）のいずれかを設定"
                prompt+=$'\n'"  例: Architect不要・Designer不要なら → <!-- PHASE_DECISION: architect=skip, designer=skip -->"
            fi
            prompt+="$no_code_constraint"
            ;;
        architect)
            prompt+="Planner の分解結果に基づき、モジュール構造・責務分担・データフローの設計方針を提示してください。"
            prompt+="$no_code_constraint"
            ;;
        designer)
            prompt+="Architect の設計方針に基づき、API・型・IF・シーケンスの詳細を定義してください。"
            prompt+="$no_code_constraint"
            ;;
        coder)
            prompt+="設計に基づき最小差分で実装してください。ユニットテスト（正常系・異常系・境界値）も実装してください。"
            if [[ -n "${BUILD_COMMAND:-}" && -n "${TEST_COMMAND:-}" ]]; then
                prompt+=$'\n'"ビルド・テストコマンド: ${BUILD_COMMAND} && ${TEST_COMMAND}"
            fi
            ;;
        tester)
            prompt+="Coder が実装したテストを実行し、カバレッジと品質を検証してください。テストコードは書かず、不足があれば Coder への差し戻し指示を出してください。"
            if [[ -n "${TEST_COMMAND:-}" ]]; then
                prompt+=$'\n'"テスト実行: ${TEST_COMMAND}"
            fi
            if [[ -n "${COVERAGE_COMMAND:-}" ]]; then
                prompt+=$'\n'"カバレッジ: ${COVERAGE_COMMAND}"
            fi
            prompt+="$no_code_constraint"
            ;;
        reviewer)
            prompt+="5層レビュー（セキュリティ・品質・パフォーマンス・保守性・HITL）を実施してください。"
            prompt+=$'\n'"レビューガイドライン: .github/ai-workflow/docs/for-agents/CODE_REVIEW_GUIDELINES.md"
            # プロジェクト固有チェックが存在すれば参照
            local project_review_file="$FRAMEWORK_DIR/project/review.md"
            if [[ -f "$project_review_file" ]]; then
                prompt+=$'\n'"プロジェクト固有チェック: .github/ai-workflow/project/review.md（必ず参照すること）"
            fi
            # プロジェクト固有パフォーマンスガイドが存在すれば参照
            local project_perf_file="$FRAMEWORK_DIR/project/performance.md"
            if [[ -f "$project_perf_file" ]]; then
                prompt+=$'\n'"プロジェクト固有パフォーマンス: .github/ai-workflow/project/performance.md"
            fi
            prompt+=$'\n\n'"レビュー結果に応じたアクション:"
            prompt+=$'\n'"- 🔴 CRITICAL/🟠 HIGH: サマリーの判定を「ブロック」に設定。Coderへの差し戻しが必要です。"
            prompt+=$'\n'"- 🟡 MEDIUM/🟢 LOW: サマリーの判定を「承認」または「注意」に設定。軽微な指摘は gh issue create で別Issueを作成してください。"
            prompt+=$'\n\n'"サマリーファイルの判定欄には必ず「承認」「注意」「ブロック」のいずれかを記載してください。"
            prompt+=$'\n'"また、サマリーファイルの先頭行に以下の構造化メタデータを必ず出力してください（自動パースに使用）:"
            prompt+=$'\n'"  形式: <!-- REVIEW_VERDICT: VERDICT -->"
            prompt+=$'\n'"  VERDICT は approved（承認/注意）または blocked（ブロック）のいずれかを設定"
            prompt+="$no_code_constraint"
            ;;
        *)
            # カスタムフェーズ: 汎用指示
            prompt+="エージェント定義に従って作業を実施してください。"
            ;;
    esac

    # プロジェクト固有の追加指示
    if [[ -n "$extra_instructions" ]]; then
        prompt+=$'\n\n'"$extra_instructions"
    fi

    echo "$prompt"
}
