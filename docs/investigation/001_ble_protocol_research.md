# SwitchBot Plug Mini BLE制御 CLI ツール — 調査結果

> 調査日: 2026-02-12

## 1. BLE プロトコル仕様（公式API）

SwitchBot は BLE API を公式公開している。
- リポジトリ: https://github.com/OpenWonderLabs/SwitchBotAPI-BLE
- Plug Mini 仕様: https://github.com/OpenWonderLabs/SwitchBotAPI-BLE/blob/latest/devicetypes/plugmini.md

### デバイス識別

| 項目 | 値（公式API） | 実機での値 |
|---|---|---|
| デバイスタイプ | `g` (0x67) | **`j` (0x6a)** — JP版 |
| Company ID (Manufacture Data) | `0x0969` | `0x0969` |
| Service UUID (SCAN_RSP Service Data) | `0xfd3d` | `0xfd3d` |

> **注意**: 公式 API ドキュメントではデバイスタイプ `g` だが、日本版 Plug Mini は `j` (0x6a)。
> 登録モード中は大文字 `J` (0x4a) に変化する。詳細は `002_ble_snapshot_comparison.md` 参照。

### GATT Characteristic UUID

| 役割 | UUID |
|---|---|
| TX (端末→デバイス) | `cba20002-224d-11e6-9fb8-0002a5d5c51b` |
| RX (デバイス→端末, notify) | `cba20003-224d-11e6-9fb8-0002a5d5c51b` |

### コマンド体系

パケット構造: `0x57` (Magic Number) + `0x0F` (Header: expansion command) + Payload
MTU = 20 bytes

| 操作 | 送信コマンド (REQ) | 応答 (RESP) |
|---|---|---|
| **電源ON** | `0x570f50010180` | `0x0180` |
| **電源OFF** | `0x570f50010100` | `0x0100` |
| **トグル** | `0x570f50010280` | — |
| **状態取得** | `0x570f5101` | `0x01` + `0x00`(OFF)/`0x80`(ON) |

### ブロードキャスト情報

ADV_IND の Manufacture Data（公式ドキュメント上のバイトオフセットと、bleak で取得する場合の対応）:

| 公式Byte | bleak Byte | 内容 | 備考 |
|---|---|---|---|
| 0-1 | — | UUID (`0x0969`) | bleak が Company ID として分離済み |
| 2-7 | 0-5 | MAC Address (big-endian) | bleak の manufacturer_data[0x0969] の先頭6バイト |
| 8 | 6 | Sequence Number (1-255) | |
| 9 | 7 | 状態 bit[7]: `0x80`=ON, `0x00`=OFF | |
| 10 | 8 | bit[0]: delay, bit[1]: timer, bit[4]: UTC同期済み | |
| 11 | 9 | WiFi RSSI | WiFi未接続時は 0x00 |
| 12-13 | 10-11 | Overload(bit7) + Power(15bit, 現在電力W) | |

> **実機での注意点**: bleak は Company ID (2バイト) を辞書キーとして分離するため、
> `manufacturer_data[0x0969]` のバイトオフセットは公式ドキュメントより2ずれる。
> 公式 Byte 9 → bleak Byte 7 が電源状態。

### Service Data

`0xfd3d` の Service Data は3バイト:

| Byte | 内容 | 備考 |
|---|---|---|
| 0 | デバイスタイプ | `j` (0x6a) = Plug Mini JP, `g` (0x67) = Plug Mini US/EU |
| 1 | 不明 | |
| 2 | 不明 (0x64 = 100) | |

> **デバイス判定は Service Data byte[0] で行うべき**。
> Manufacturer Data byte[0] は MAC アドレスの先頭であり、デバイスタイプではない。

### 暗号化・認証

**不要** — Plug Mini は Lock 等と異なり、BLEコマンドに暗号化キー・ペアリング・認証は一切不要。

- GATT Characteristic への write に認証要求なし
- BLE 到達範囲（約10m）内であれば誰でも操作可能
- SwitchBot アプリへの登録はクラウド連携目的であり、BLE セキュリティには影響しない
- アプリ登録後も BLE 経由の認証なし操作が可能（実験で確認済み）
- 詳細は `002_ble_snapshot_comparison.md` 参照

## 2. 実装技術スタック

### 推奨: Python + bleak

| 項目 | 詳細 |
|---|---|
| ライブラリ | [bleak](https://github.com/hbldh/bleak) v2.1.1 (MIT License) |
| バックエンド | BlueZ (Linux) 経由の D-Bus API |
| 対応Python | 3.10+ |
| 対応BlueZ | 5.55+ |
| 特徴 | asyncio ベース、クロスプラットフォーム、GATT read/write/notify 対応 |

### bleak の基本パターン

```python
import asyncio
from bleak import BleakClient, BleakScanner

# スキャン
devices = await BleakScanner.discover()

# 接続 & コマンド送信
async with BleakClient(address) as client:
    await client.write_gatt_char(TX_UUID, command_bytes)
```

## 3. 既存参考実装

### pySwitchbot (Home Assistant 公式ライブラリ)

- リポジトリ: https://github.com/sblibs/pySwitchbot
- ライセンス: MIT
- Plug Mini 対応: `switchbot/devices/plug.py`
- bleak ベースで Plug Mini の ON/OFF を実装済み

```python
# pySwitchbot の Plug Mini 実装 (抜粋)
REQ_HEADER = "570f"
PLUG_ON_KEY  = f"{REQ_HEADER}50010180"
PLUG_OFF_KEY = f"{REQ_HEADER}50010100"
```

## 4. 現環境の状態

| 要素 | 状態 | 備考 |
|---|---|---|
| Bluetooth アダプタ | ✓ 検出済み | `E8:48:B8:C8:20:00`, Powered: yes |
| BlueZ | ✓ 5.64 | 要件5.55+を満たす |
| Python | ✓ 3.10.12 | 要件3.10+を満たす |
| bleak | ✓ 2.1.1 | pip install bleak 済み |

## 5. 実機テスト結果 (2026-02-12)

### 検出デバイス

| アドレス | デバイスタイプ | 備考 |
|---|---|---|
| 3C:84:27:B2:7B:BE | `j` (0x6a) Plug Mini JP | |
| C0:4E:30:95:CE:1E | `j` (0x6a) Plug Mini JP | |
| 3C:84:27:B3:12:02 | `j` (0x6a) Plug Mini JP | |
| 0C:4E:A0:33:8F:26 | `j` (0x6a) Plug Mini JP | 手元の実験用デバイス |

### 全コマンド動作確認

| コマンド | 結果 |
|---|---|
| `scan --timeout 10` | 3〜4台の Plug Mini を検出 |
| `status --addr XXX` | ON/OFF 状態を正常取得 |
| `off --addr XXX` | 電源 OFF 成功、LED 消灯確認 |
| `on --addr XXX` | 電源 ON 成功、LED 点灯確認 |
| `toggle --addr XXX` | ON↔OFF 切替成功 |

### GATT サービス構造（実機）

| サービス UUID | 説明 |
|---|---|
| `00001801-...-00805f9b34fb` | Generic Attribute Profile |
| `cba20d00-...-0002a5d5c51b` | SwitchBot 独自サービス |

| Characteristic UUID | プロパティ | 用途 |
|---|---|---|
| `00002a05-...` | indicate | Service Changed |
| `cba20003-...` | notify | RX（デバイス→端末の応答） |
| `cba20002-...` | write-without-response, write | TX（端末→デバイスのコマンド送信） |

認証・パスワード・暗号化に関連するサービスや特性は一切存在しない。

### 公式ドキュメントとの差異

| 項目 | 公式ドキュメント | 実機 |
|---|---|---|
| デバイスタイプ | `g` (0x67) | `j` (0x6a) — JP版 |
| Manufacturer Data byte[0] | デバイスタイプ | MAC アドレス先頭バイト |
| デバイス識別方法 | Manufacturer Data | Service Data byte[0] が正確 |
| 電源状態オフセット | 公式 byte[9] | bleak byte[7]（Company ID 2バイト分ずれ） |

### 接続安定性

- BLE 接続タイムアウトが発生することがある
- `hciconfig hci0 reset` 後にリトライすると成功率が上がる
- `sudo` が必要な場合がある（BlueZ の権限設定による）

## 6. SwitchBot アプリ登録の影響調査

電源ボタン2秒長押しで「アプリ登録モード」に入った前後の BLE 状態を比較。

### 主な発見

1. **登録モード中**: Service Data byte[0] が小文字 `j` (0x6a) → 大文字 `J` (0x4a) に変化
2. **アプリ登録後**: WiFi 接続 (byte[9]: 0x00→0x3f) と UTC 同期 (byte[8]: 0x00→0x10) が有効化
3. **GATT サービス構造は全フェーズで完全に同一** — 認証用サービスの追加なし
4. **アプリ登録後も BLE 経由の認証なし操作が可能**

### セキュリティ上の結論

- Plug Mini はハードウェア仕様として BLE 認証を要求しない
- アプリ登録はクラウド連携（WiFi/タイマー/リモート操作）のためのもの
- BLE 到達範囲内（約10m）であれば、誰でも ON/OFF 操作可能
- ソフトウェアレベル（CLI の PIN やアドレス許可リストなど）で制限を追加しても、別の BLE クライアントで迂回可能

詳細データは `002_ble_snapshot_comparison.md` 参照。

## 7. CLI ツール設計案

### ディレクトリ構造

```
switchbot-plug-controller/
├── pyproject.toml
├── src/
│   └── switchbot_plug/
│       ├── __init__.py
│       ├── cli.py          # CLIエントリポイント (argparse or click)
│       ├── scanner.py      # BLEスキャン・デバイス検出
│       ├── plug.py         # Plug Mini BLE通信コア
│       └── protocol.py     # BLEプロトコル定数・パケット構築
└── tests/
```

### 想定コマンド

```bash
switchbot-plug scan                      # 周囲のPlug Miniを検出
switchbot-plug on  --addr XX:XX:XX:XX    # 電源ON
switchbot-plug off --addr XX:XX:XX:XX    # 電源OFF
switchbot-plug toggle --addr XX:XX:XX:XX # トグル
switchbot-plug status --addr XX:XX:XX:XX # 状態取得
```

### 依存パッケージ

- `bleak` — BLE通信 (必須)
- `click` — CLIフレームワーク (推奨、argparse でも可)

## 8. 結論

- **技術的に実現可能**。公式BLE APIが公開されており、暗号化不要で比較的シンプル
- **bleak** 1パッケージで BLEスキャン・接続・コマンド送信がすべて可能
- **pySwitchbot** の `plug.py` が動作実績のある参考実装として利用可能
- 現環境のBluetooth/BlueZ/Pythonはすべて要件を満たしている
- **実機テスト完了** — scan/on/off/toggle/status 全コマンドが正常動作
- **JP版対応** — デバイスタイプ `j` (0x6a) を追加して対応済み
- **セキュリティ** — BLE レベルの認証は不可。アプリ登録も BLE セキュリティに影響しない
