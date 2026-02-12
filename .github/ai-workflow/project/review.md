# switchbot-plug-controller 固有レビューチェック

> 🤖 **対象読者: AI（Reviewerエージェント）** — レビュー時にAIが参照するプロジェクト固有チェック項目

> このファイルは `docs/for-agents/CODE_REVIEW_GUIDELINES.md` の汎用チェックリストを補完する、
> switchbot-plug-controller プロジェクト固有のレビュー項目です。

---

## 追加チェックリスト

### BLE 通信 (switchbot-plug-controller 固有)

| ID | 項目 | 重要度 | 説明 |
|----|------|--------|------|
| B01 | GATT UUID 正確性 | 必須 | TX: `cba20002-...`, RX: `cba20003-...` が正しく使用されている |
| B02 | コマンドパケット | 必須 | Magic Number `0x57` + Header `0x0F` + Payload の形式を遵守 |
| B03 | 接続タイムアウト | 高 | BLE接続にタイムアウト処理が設定されている |
| B04 | レスポンス検証 | 高 | RESP パケットのバイトを適切に検証している |
| B05 | 切断処理 | 高 | BleakClient が確実に切断される（async with 推奨） |

### asyncio / 非同期処理 (switchbot-plug-controller 固有)

| ID | 項目 | 重要度 | 説明 |
|----|------|--------|------|
| A01 | asyncio.run() | 高 | CLI エントリポイントで正しく使用 |
| A02 | async with | 高 | BleakClient は async with で管理（接続リーク防止） |
| A03 | 例外ハンドリング | 高 | BleakError, asyncio.TimeoutError を適切にキャッチ |
| A04 | タイムアウト設定 | 中 | asyncio.wait_for() で適切なタイムアウトを設定 |

### CLI / UX (switchbot-plug-controller 固有)

| ID | 項目 | 重要度 | 説明 |
|----|------|--------|------|
| U01 | MACアドレス形式 | 中 | XX:XX:XX:XX:XX:XX 形式のバリデーション |
| U02 | エラーメッセージ | 高 | デバイス未検出・接続失敗時にユーザーフレンドリーなメッセージ |
| U03 | 終了コード | 中 | 成功=0, エラー=1 で適切に終了 |

### テスト (switchbot-plug-controller 固有)

| ID | 項目 | 重要度 | 説明 |
|----|------|--------|------|
| T01 | BLEモック | 必須 | BleakClient / BleakScanner を unittest.mock でモック |
| T02 | 実デバイス不要 | 必須 | すべてのテストが実BLEデバイスなしで実行可能 |
| T03 | pytest-asyncio | 高 | async テストに pytest-asyncio を使用 |
| T04 | 異常系テスト | 高 | 接続失敗・タイムアウト・不正レスポンスのテストが存在 |

---

## プロジェクト固有の注意事項

- **暗号化不要**: Plug Mini は暗号化キー不要。不必要な暗号化処理を追加しない
- **BLE権限**: Linux での BLE スキャンには権限が必要な場合がある。エラーメッセージで案内
- **テストでの BLE モック**: 実デバイスなしでテスト可能な設計を維持

---

## ローカルで確認すべきコマンド

```bash
# テスト実行
pytest

# カバレッジ
pytest --cov=switchbot_plug --cov-report=term-missing

# リント
ruff check src/ tests/

# 型チェック
mypy src/
```
