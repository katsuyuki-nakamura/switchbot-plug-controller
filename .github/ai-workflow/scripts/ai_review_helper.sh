#!/bin/bash
#
# AI Code Review Helper Script
# セルフレビュー用の差分抽出・フォーマットツール
#
# Usage:
#   ./ai_review_helper.sh                    # ステージング済み変更をレビュー形式で出力
#   ./ai_review_helper.sh --last             # 直前のコミットをレビュー
#   ./ai_review_helper.sh --commits 3        # 直近3コミットをレビュー
#   ./ai_review_helper.sh --branch main      # mainブランチからの差分をレビュー
#   ./ai_review_helper.sh --file path/to.kt  # 特定ファイルの変更をレビュー
#   ./ai_review_helper.sh --module NAME      # 特定モジュールをレビュー
#   ./ai_review_helper.sh --all              # プロジェクト全体をレビュー
#   ./ai_review_helper.sh --list-modules     # 利用可能なモジュール一覧を表示
#   ./ai_review_helper.sh --level 2          # レビューレベルを指定（デフォルト: 2）

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}" && git rev-parse --show-toplevel 2>/dev/null || cd "${SCRIPT_DIR}/../../.." && pwd)"

# デフォルト設定
REVIEW_LEVEL=2
DIFF_TARGET="staged"
SPECIFIC_FILE=""
COMMITS_COUNT=1
BRANCH_NAME=""
MODULE_NAME=""
REVIEW_MODE="diff"  # diff, module, all

# モジュール一覧を settings.gradle.kts から自動検出
detect_modules() {
    local settings_file="${PROJECT_ROOT}/settings.gradle.kts"
    if [[ -f "$settings_file" ]]; then
        grep -oP 'include\s*\(\s*":\K[^"]+' "$settings_file" 2>/dev/null | sort
    else
        # フォールバック: src/ ディレクトリがあるサブディレクトリ
        find "$PROJECT_ROOT" -maxdepth 2 -name 'src' -type d 2>/dev/null | \
            xargs -I{} dirname {} | sed "s|${PROJECT_ROOT}/||" | sort
    fi
}

AVAILABLE_MODULES=()
load_modules() {
    if [[ ${#AVAILABLE_MODULES[@]} -eq 0 ]]; then
        while IFS= read -r mod; do
            AVAILABLE_MODULES+=("$mod")
        done < <(detect_modules)
    fi
}

# カラー出力
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

print_header() {
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BLUE}  AI Code Review Helper${NC}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

print_usage() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

差分ベースのレビュー:
    --staged            ステージング済み変更をレビュー（デフォルト）
    --last              直前のコミットをレビュー
    --commits N         直近Nコミットをレビュー
    --branch BRANCH     指定ブランチからの差分をレビュー
    --file FILE         特定ファイルの変更をレビュー

モジュールベースのレビュー:
    --module NAME       特定モジュールの全コードをレビュー
    --all               プロジェクト全体をレビュー（概要のみ）
    --list-modules      利用可能なモジュール一覧を表示

共通オプション:
    --level LEVEL       レビューレベル（1/2/3、デフォルト: 2）
    --help, -h          このヘルプを表示

Examples:
    $(basename "$0")                                 # ステージング済みをLevel 2でレビュー
    $(basename "$0") --last --level 1                # 直前コミットをLevel 1でレビュー
    $(basename "$0") --module FunctionAuthorizationService --level 3
                                                     # モジュール全体をLevel 3でレビュー
    $(basename "$0") --all                           # プロジェクト全体の概要レビュー
EOF
}

list_modules() {
    load_modules
    echo -e "${CYAN}利用可能なモジュール:${NC}"
    echo ""
    for module in "${AVAILABLE_MODULES[@]}"; do
        local module_path="${PROJECT_ROOT}/${module}"
        if [[ -d "$module_path" ]]; then
            local kt_count
            kt_count=$(find "$module_path/src" -name "*.kt" 2>/dev/null | wc -l)
            echo -e "  ${GREEN}✓${NC} ${module} (${kt_count} Kotlin files)"
        else
            echo -e "  ${RED}✗${NC} ${module} (not found)"
        fi
    done
    echo ""
    echo "使用例: $(basename "$0") --module FunctionAuthorizationService --level 3"
}

validate_module() {
    load_modules
    local module="$1"
    for m in "${AVAILABLE_MODULES[@]}"; do
        if [[ "$m" == "$module" ]]; then
            return 0
        fi
    done
    return 1
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --staged)
                DIFF_TARGET="staged"
                REVIEW_MODE="diff"
                shift
                ;;
            --last)
                DIFF_TARGET="last"
                REVIEW_MODE="diff"
                shift
                ;;
            --commits)
                DIFF_TARGET="commits"
                REVIEW_MODE="diff"
                COMMITS_COUNT="$2"
                shift 2
                ;;
            --branch)
                DIFF_TARGET="branch"
                REVIEW_MODE="diff"
                BRANCH_NAME="$2"
                shift 2
                ;;
            --file)
                SPECIFIC_FILE="$2"
                REVIEW_MODE="diff"
                shift 2
                ;;
            --module)
                MODULE_NAME="$2"
                REVIEW_MODE="module"
                shift 2
                ;;
            --all)
                REVIEW_MODE="all"
                shift
                ;;
            --list-modules)
                list_modules
                exit 0
                ;;
            --level)
                REVIEW_LEVEL="$2"
                shift 2
                ;;
            --help|-h)
                print_usage
                exit 0
                ;;
            *)
                echo -e "${RED}Error: Unknown option: $1${NC}"
                print_usage
                exit 1
                ;;
        esac
    done
}

get_diff() {
    local diff_args=()

    case $DIFF_TARGET in
        staged)
            diff_args+=("--staged")
            ;;
        last)
            diff_args+=("HEAD~1")
            ;;
        commits)
            diff_args+=("HEAD~${COMMITS_COUNT}")
            ;;
        branch)
            diff_args+=("${BRANCH_NAME}..HEAD")
            ;;
    esac

    if [[ -n "$SPECIFIC_FILE" ]]; then
        diff_args+=("--" "$SPECIFIC_FILE")
    fi

    git diff "${diff_args[@]}" 2>/dev/null || true
}

get_diff_stat() {
    local stat_args=("--stat")

    case $DIFF_TARGET in
        staged)
            stat_args+=("--staged")
            ;;
        last)
            stat_args+=("HEAD~1")
            ;;
        commits)
            stat_args+=("HEAD~${COMMITS_COUNT}")
            ;;
        branch)
            stat_args+=("${BRANCH_NAME}..HEAD")
            ;;
    esac

    if [[ -n "$SPECIFIC_FILE" ]]; then
        stat_args+=("--" "$SPECIFIC_FILE")
    fi

    git diff "${stat_args[@]}" 2>/dev/null || true
}

get_changed_files() {
    local files_args=("--name-only")

    case $DIFF_TARGET in
        staged)
            files_args+=("--staged")
            ;;
        last)
            files_args+=("HEAD~1")
            ;;
        commits)
            files_args+=("HEAD~${COMMITS_COUNT}")
            ;;
        branch)
            files_args+=("${BRANCH_NAME}..HEAD")
            ;;
    esac

    if [[ -n "$SPECIFIC_FILE" ]]; then
        files_args+=("--" "$SPECIFIC_FILE")
    fi

    git diff "${files_args[@]}" 2>/dev/null || true
}

get_level_description() {
    case $REVIEW_LEVEL in
        1)
            echo "Level 1: Quick Check（軽微な変更向け）"
            ;;
        2)
            echo "Level 2: Standard Review（通常の機能追加・バグ修正向け）"
            ;;
        3)
            echo "Level 3: Deep Review（アーキテクチャ変更・セキュリティ関連向け）"
            ;;
        *)
            echo "Level 2: Standard Review（デフォルト）"
            ;;
    esac
}

detect_focus_areas() {
    local files
    files=$(get_changed_files)

    local focus=()

    # セキュリティ関連
    if echo "$files" | grep -qE "(ContentProvider|Permission|Auth|Security|Crypto)"; then
        focus+=("セキュリティ")
    fi

    # パフォーマンス関連
    if echo "$files" | grep -qE "(Adapter|Cache|Database|Sync)"; then
        focus+=("パフォーマンス")
    fi

    # 非同期処理
    if echo "$files" | grep -qE "(Coroutine|Flow|Subscription|Apollo)"; then
        focus+=("非同期処理")
    fi

    # テスト
    if echo "$files" | grep -qE "(Test|test)"; then
        focus+=("テスト品質")
    fi

    if [[ ${#focus[@]} -eq 0 ]]; then
        focus+=("全般")
    fi

    echo "${focus[*]}" | tr ' ' ', '
}

# モジュールの構造情報を取得
get_module_structure() {
    local module="$1"
    local module_path="${PROJECT_ROOT}/${module}"

    echo "### ディレクトリ構造"
    echo "\`\`\`"
    find "$module_path/src" -type f -name "*.kt" 2>/dev/null | \
        sed "s|${PROJECT_ROOT}/||g" | \
        sort
    echo "\`\`\`"
}

# モジュールの統計情報を取得
get_module_stats() {
    local module="$1"
    local module_path="${PROJECT_ROOT}/${module}"

    local kt_files
    local total_lines
    local test_files

    kt_files=$(find "$module_path/src/main" -name "*.kt" 2>/dev/null | wc -l)
    test_files=$(find "$module_path/src/test" -name "*.kt" 2>/dev/null | wc -l)
    total_lines=$(find "$module_path/src/main" -name "*.kt" -exec cat {} \; 2>/dev/null | wc -l)

    echo "| 項目 | 値 |"
    echo "|------|-----|"
    echo "| Kotlinソースファイル | ${kt_files} |"
    echo "| テストファイル | ${test_files} |"
    echo "| 総行数（main） | ${total_lines} |"
}

# モジュールの主要ファイル一覧を取得
get_module_key_files() {
    local module="$1"
    local module_path="${PROJECT_ROOT}/${module}/src/main"

    echo "### 主要ファイル"
    echo ""

    # サービス、プロバイダー、マネージャーなど重要なクラスを抽出
    find "$module_path" -name "*.kt" 2>/dev/null | while read -r file; do
        local basename
        basename=$(basename "$file" .kt)
        if [[ "$basename" =~ (Service|Provider|Manager|Adapter|Helper|Client)$ ]]; then
            local rel_path
            rel_path=$(echo "$file" | sed "s|${PROJECT_ROOT}/||g")
            echo "- \`${rel_path}\`"
        fi
    done
}

# モジュールレビュー用プロンプト生成
generate_module_review_prompt() {
    local module="$1"
    local module_path="${PROJECT_ROOT}/${module}"

    if [[ ! -d "$module_path" ]]; then
        echo -e "${RED}Error: モジュール '${module}' が見つかりません${NC}"
        exit 1
    fi

    cat << EOF
# モジュールレビュー依頼

## レビュー設定
- **レベル**: $(get_level_description)
- **対象モジュール**: ${module}
- **レビュータイプ**: モジュール全体レビュー

## モジュール統計
$(get_module_stats "$module")

$(get_module_key_files "$module")

$(get_module_structure "$module")

## レビュー観点
このモジュール全体を以下の観点でレビューしてください：

### アーキテクチャ
- 責務分離は適切か
- 依存関係は正しい方向か
- テスタビリティは確保されているか

### コード品質
- コーディング規約に従っているか
- 適切なエラーハンドリングがあるか
- ドキュメント/コメントは十分か

### セキュリティ
- 機密情報の取り扱いは適切か
- 入力値の検証があるか
- 権限チェックは適切か

### パフォーマンス
- Memory Churn の問題がないか
- 適切なスレッドで実行されているか
- リソースリークがないか

### 未実装/TODO
- 未実装の機能はあるか
- TODO/FIXMEコメントの洗い出し

## 参照
- レビューガイドライン: .github/ai-workflow/docs/for-agents/CODE_REVIEW_GUIDELINES.md
- パフォーマンスガイド: .github/ai-workflow/docs/for-agents/performance_guidelines.md
- 開発ガイドライン: .github/copilot-instructions.md
EOF
}

# プロジェクト全体レビュー用プロンプト生成
generate_all_review_prompt() {
    load_modules
    cat << EOF
# プロジェクト全体レビュー依頼

## レビュー設定
- **レベル**: $(get_level_description)
- **対象**: CloudSyncManager プロジェクト全体
- **レビュータイプ**: アーキテクチャ概要レビュー

## プロジェクト構成

### モジュール一覧
EOF

    for module in "${AVAILABLE_MODULES[@]}"; do
        local module_path="${PROJECT_ROOT}/${module}"
        if [[ -d "$module_path/src/main" ]]; then
            local kt_count
            kt_count=$(find "$module_path/src/main" -name "*.kt" 2>/dev/null | wc -l)
            echo "- **${module}**: ${kt_count} Kotlin files"
        fi
    done

    cat << EOF

## レビュー観点

### 全体アーキテクチャ
- モジュール間の依存関係は適切か
- 責務分担は明確か
- 循環依存がないか

### 一貫性
- 命名規則は統一されているか
- エラーハンドリングパターンは統一されているか
- ログ出力パターンは統一されているか

### 技術的負債
- 未完了のTODO/FIXMEがないか
- 非推奨APIの使用がないか
- テストカバレッジは十分か

### セキュリティ
- 機密情報の管理は適切か
- ContentProvider/Serviceのexport設定は適切か

## 参照
- レビューガイドライン: .github/ai-workflow/docs/for-agents/CODE_REVIEW_GUIDELINES.md
- 開発ガイドライン: .github/copilot-instructions.md
- 依存関係: .github/copilot-instructions.md の「依存関係まとめ」セクション
EOF
}

generate_review_prompt() {
    local diff_content
    local stat_content
    local files_content
    local focus_areas

    diff_content=$(get_diff)
    stat_content=$(get_diff_stat)
    files_content=$(get_changed_files)
    focus_areas=$(detect_focus_areas)

    if [[ -z "$diff_content" ]]; then
        echo -e "${YELLOW}Warning: 差分が見つかりませんでした${NC}"
        echo ""
        echo "確認してください："
        echo "  - git status でステージング状態を確認"
        echo "  - --last オプションで直前コミットを対象にする"
        exit 1
    fi

    cat << EOF
# コードレビュー依頼

## レビュー設定
- **レベル**: $(get_level_description)
- **フォーカス**: ${focus_areas}

## 変更統計
\`\`\`
${stat_content}
\`\`\`

## 変更ファイル一覧
\`\`\`
${files_content}
\`\`\`

## コンテキスト
- **変更目的**: [この変更で達成したいことを記入]
- **影響範囲**: [影響を受けるモジュール/機能を記入]

## レビュー対象
以下の差分をレビューしてください：

\`\`\`diff
${diff_content}
\`\`\`

## 特に確認してほしい点
1. [懸念点があれば記入]
2. [懸念点があれば記入]

## 参照
- レビューガイドライン: .github/ai-workflow/docs/for-agents/CODE_REVIEW_GUIDELINES.md
- 開発ガイドライン: .github/copilot-instructions.md
EOF
}

main() {
    cd "$PROJECT_ROOT"

    parse_args "$@"

    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        echo -e "${RED}Error: Gitリポジトリ内で実行してください${NC}"
        exit 1
    fi

    print_header
    echo ""

    case $REVIEW_MODE in
        diff)
            echo -e "${GREEN}レビュープロンプトを生成中（差分ベース）...${NC}"
            echo ""
            generate_review_prompt
            ;;
        module)
            if ! validate_module "$MODULE_NAME"; then
                echo -e "${RED}Error: 不明なモジュール '${MODULE_NAME}'${NC}"
                echo ""
                list_modules
                exit 1
            fi
            echo -e "${GREEN}モジュールレビュープロンプトを生成中: ${MODULE_NAME}${NC}"
            echo ""
            generate_module_review_prompt "$MODULE_NAME"
            ;;
        all)
            echo -e "${GREEN}プロジェクト全体レビュープロンプトを生成中...${NC}"
            echo ""
            generate_all_review_prompt
            ;;
    esac
}

main "$@"
