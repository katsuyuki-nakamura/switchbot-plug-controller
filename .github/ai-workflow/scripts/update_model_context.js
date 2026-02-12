// VS Code の LanguageModelChat API から maxInputTokens を取得し、
// model_context.json を更新するスクリプト。
// VS Code のタスクまたは Developer Tools コンソールから実行。

// ─── 方法1: Developer Tools コンソール (Ctrl+Shift+I) ───
// 以下を VS Code の Developer Tools コンソールに貼り付けて実行:
//
//   const vscodeApi = require('vscode');
//   const models = await vscodeApi.lm.selectChatModels();
//   const result = {};
//   models.forEach(m => { result[m.id] = m.maxInputTokens; });
//   console.log(JSON.stringify(result, null, 2));
//
// 出力された JSON を model_context.json の "models" にコピー。

// ─── 方法2: この JS を VS Code 拡張の evaluateInHost 等で実行 ───
// (将来の拡張ポイント)

// ─── 方法3: VS Code タスクから呼び出す簡易スクリプト ───
// tasks.json の "update-model-context" タスクが以下の手順を自動化:
// 1. VS Code 拡張APIでモデル情報を取得
// 2. model_context.json を更新

async function updateModelContext() {
    const vscode = require('vscode');

    try {
        const models = await vscode.lm.selectChatModels();
        const result = {};

        for (const model of models) {
            // Copilot のモデルのみ対象（vendor: copilot）
            if (model.vendor === 'copilot') {
                result[model.id] = model.maxInputTokens;
            }
        }

        console.log('=== Model Context Windows (maxInputTokens) ===');
        console.log(JSON.stringify(result, null, 2));
        console.log('');
        console.log('上記の値を .github/ai-workflow/model_context.json にコピーしてください。');

        return result;
    } catch (error) {
        console.error('Error fetching models:', error.message);
        console.log('VS Code の拡張ホスト内で実行してください。');
    }
}

// Export for use in VS Code extension context
if (typeof module !== 'undefined') {
    module.exports = { updateModelContext };
}
