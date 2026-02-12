# switchbot-plug-controller 固有のパフォーマンス考慮事項

> 🤖 **対象読者: AI（エージェント）** — コード生成・レビュー時にAIが参照するプロジェクト固有パフォーマンス指針
> 汎用ガイドライン: `docs/for-agents/performance_guidelines.md` を参照

## 1. BLE 接続管理

### 接続の確実な解放

```python
# ❌ 悪い例: 明示的な切断なし
client = BleakClient(address)
await client.connect()
await client.write_gatt_char(TX_UUID, command)
# client が GC されるまで接続が残る

# ✓ 良い例: async with で確実に切断
async with BleakClient(address) as client:
    await client.write_gatt_char(TX_UUID, command)
# ここで自動的に disconnect
```

### タイムアウト設定

```python
# ❌ 悪い例: タイムアウトなし（永久ブロック）
await client.connect()

# ✓ 良い例: 適切なタイムアウト
async with BleakClient(address, timeout=10.0) as client:
    response = await asyncio.wait_for(
        client.write_gatt_char(TX_UUID, command, response=True),
        timeout=5.0
    )
```

### 接続の再利用

```python
# ❌ 悪い例: コマンド毎に接続・切断
async def turn_on(address):
    async with BleakClient(address) as client:
        await client.write_gatt_char(TX_UUID, ON_CMD)

async def get_status(address):
    async with BleakClient(address) as client:
        # 再接続のオーバーヘッド...

# ✓ 良い例: 複数操作は1回の接続で
async def turn_on_and_verify(address):
    async with BleakClient(address) as client:
        await client.write_gatt_char(TX_UUID, ON_CMD)
        # 同じ接続で状態確認
        await client.write_gatt_char(TX_UUID, STATUS_CMD)
```

## 2. BLE スキャン最適化

### スキャン時間の制限

```python
# ❌ 悪い例: 長時間スキャン
devices = await BleakScanner.discover(timeout=30.0)  # 30秒は長すぎる

# ✓ 良い例: 適切なスキャン時間
devices = await BleakScanner.discover(timeout=5.0)  # 5秒で十分
```

### フィルタリングの早期適用

```python
# ❌ 悪い例: 全デバイスをスキャンしてからフィルタ
devices = await BleakScanner.discover()
plug_minis = [d for d in devices if is_plug_mini(d)]

# ✓ 良い例: スキャン中にフィルタ（Service UUID で絞り込み）
devices = await BleakScanner.discover(
    service_uuids=["cba20d00-224d-11e6-9fb8-0002a5d5c51b"]
)
```

## 3. asyncio パターン

### イベントループの適切な管理

```python
# ❌ 悪い例: ネストしたイベントループ
def main():
    loop = asyncio.get_event_loop()  # 非推奨
    loop.run_until_complete(async_main())

# ✓ 良い例: asyncio.run() を使用
def main():
    asyncio.run(async_main())
```

### 不要な await の排除

```python
# ❌ 悪い例: 同期処理を不必要に await
async def build_command(action):
    command = await asyncio.to_thread(construct_packet, action)  # 不要
    return command

# ✓ 良い例: 同期処理はそのまま
def build_command(action):
    return construct_packet(action)  # bytes 構築は同期で十分
```

## 4. メモリ効率

### bytes の効率的な構築

```python
# ❌ 悪い例: 文字列経由でバイト構築
command_str = "570f50010180"
command = bytes.fromhex(command_str)  # 毎回変換

# ✓ 良い例: 定数として事前定義
PLUG_ON_CMD = bytes.fromhex("570f50010180")  # モジュールロード時に1回だけ変換
```

## 5. エラーハンドリングのパフォーマンス影響

### リトライ戦略

```python
# ❌ 悪い例: 即座にリトライ（BLEアダプタに負荷）
for attempt in range(5):
    try:
        async with BleakClient(address) as client:
            await client.write_gatt_char(TX_UUID, command)
            break
    except BleakError:
        continue  # 即座にリトライ

# ✓ 良い例: Exponential backoff
for attempt in range(3):
    try:
        async with BleakClient(address, timeout=10.0) as client:
            await client.write_gatt_char(TX_UUID, command)
            break
    except BleakError:
        if attempt < 2:
            await asyncio.sleep(2 ** attempt)  # 1s, 2s
        else:
            raise
```
