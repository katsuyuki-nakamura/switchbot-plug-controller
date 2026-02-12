# パフォーマンス最適化ガイド（Python / asyncio / BLE）

> 🤖 **対象読者: AI（エージェント）** — コード生成・レビュー時にAIが参照するパフォーマンス知識ベース

---

## 目次

1. [asyncio パフォーマンス](#1-asyncio-パフォーマンス)
2. [BLE 通信の最適化](#2-ble-通信の最適化)
3. [Python 一般的なパフォーマンス](#3-python-一般的なパフォーマンス)
4. [パフォーマンス最適化チェックリスト](#4-パフォーマンス最適化チェックリスト)

---

## 1. asyncio パフォーマンス

### コルーチンのオーバーヘッド

| 問題 | 原因 | 対策 |
|------|------|------|
| 不要な async | 同期処理を async にラップ | 同期のまま使用 |
| ループ内 await | 並列化可能な処理を逐次実行 | asyncio.gather() を使用 |
| イベントループブロック | CPU重い処理を直接実行 | asyncio.to_thread() を使用 |

### 正しい asyncio パターン

```python
# ❌ 悪い例: 不要な async
async def build_packet(action: str) -> bytes:
    return bytes.fromhex(COMMANDS[action])  # CPU 処理のみ

# ✓ 良い例: 同期関数として定義
def build_packet(action: str) -> bytes:
    return bytes.fromhex(COMMANDS[action])
```

```python
# ❌ 悪い例: 逐次スキャン
async def scan_multiple():
    result1 = await scanner1.discover()
    result2 = await scanner2.discover()
    return result1, result2

# ✓ 良い例: 並列スキャン
async def scan_multiple():
    result1, result2 = await asyncio.gather(
        scanner1.discover(),
        scanner2.discover()
    )
    return result1, result2
```

## 2. BLE 通信の最適化

### 接続管理

```python
# ❌ 悪い例: 操作毎に接続・切断
for command in commands:
    async with BleakClient(address) as client:
        await client.write_gatt_char(TX_UUID, command)
    # 毎回切断→再接続のオーバーヘッド

# ✓ 良い例: バッチ操作
async with BleakClient(address) as client:
    for command in commands:
        await client.write_gatt_char(TX_UUID, command)
```

### スキャンの最適化

```python
# ❌ 悪い例: フィルタなしの長時間スキャン
devices = await BleakScanner.discover(timeout=30.0)
plug_minis = [d for d in devices if check_manufacturer_data(d)]

# ✓ 良い例: 早期フィルタリング + 短いタイムアウト
scanner = BleakScanner(
    detection_callback=lambda d, ad: on_detection(d, ad),
    service_uuids=["cba20d00-224d-11e6-9fb8-0002a5d5c51b"]
)
async with scanner:
    await asyncio.sleep(5.0)
```

### タイムアウトとリトライ

```python
# ✓ Exponential backoff パターン
async def send_command_with_retry(
    address: str,
    command: bytes,
    max_retries: int = 3
) -> bytes:
    for attempt in range(max_retries):
        try:
            async with BleakClient(address, timeout=10.0) as client:
                return await asyncio.wait_for(
                    client.write_gatt_char(TX_UUID, command, response=True),
                    timeout=5.0
                )
        except (BleakError, asyncio.TimeoutError):
            if attempt == max_retries - 1:
                raise
            await asyncio.sleep(2 ** attempt)
```

## 3. Python 一般的なパフォーマンス

### bytes の効率的な扱い

```python
# ❌ 悪い例: 文字列結合でバイト列構築
def build_command(action_byte: int) -> bytes:
    header = bytes([0x57, 0x0f])
    payload = bytes([0x50, 0x01, action_byte])
    return header + payload  # 毎回新しい bytes を生成

# ✓ 良い例: 事前定義の定数
PLUG_ON_CMD = bytes.fromhex("570f50010180")
PLUG_OFF_CMD = bytes.fromhex("570f50010100")
```

### 定数の適切な管理

```python
# ❌ 悪い例: 毎回計算
def get_tx_uuid():
    return "cba20002-224d-11e6-9fb8-0002a5d5c51b"

# ✓ 良い例: モジュールレベル定数
TX_CHAR_UUID = "cba20002-224d-11e6-9fb8-0002a5d5c51b"
RX_CHAR_UUID = "cba20003-224d-11e6-9fb8-0002a5d5c51b"
```

## 4. パフォーマンス最適化チェックリスト

| カテゴリ | 項目 | 確認内容 |
|----------|------|----------|
| BLE接続 | 接続の再利用 | 複数操作を1接続で実行しているか |
| BLE接続 | タイムアウト | 接続・書き込みにタイムアウトがあるか |
| BLE接続 | 切断保証 | async with で確実に切断しているか |
| スキャン | スキャン時間 | 5-10秒程度に制限しているか |
| asyncio | 不要な async | 同期処理を不必要に async にしていないか |
| asyncio | ブロッキング回避 | CPU重い処理を to_thread で実行しているか |
| Python | 定数 | コマンドバイト列を定数として定義しているか |
| Python | bytes 構築 | bytes.fromhex() を定数で事前計算しているか |
