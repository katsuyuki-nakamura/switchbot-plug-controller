# SwitchBot Plug Mini BLE制御 CLI ツール — 調査結果

> 調査日: 2026-02-12

## 1. BLE プロトコル仕様（公式API）

SwitchBot は BLE API を公式公開している。
- リポジトリ: https://github.com/OpenWonderLabs/SwitchBotAPI-BLE
- Plug Mini 仕様: https://github.com/OpenWonderLabs/SwitchBotAPI-BLE/blob/latest/devicetypes/plugmini.md

### デバイス識別

| 項目 | 値 |
|---|---|
| デバイスタイプ | `g` (0x67) |
| Company ID (Manufacture Data) | `0x0969` |
| Service UUID (SCAN_RSP Service Data) | `0xfd3d` |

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

ADV_IND の Manufacture Data から以下を取得可能:

| Byte | 内容 |
|---|---|
| 0-1 | UUID (`0x0969`) |
| 2-7 | MAC Address (big-endian) |
| 8 | Sequence Number (1-255) |
| 9 | 状態 (`0x00`=OFF, `0x80`=ON) |
| 10 | bit[0]: delay, bit[1]: timer, bit[2]: UTC同期済み |
| 11 | WiFi RSSI |
| 12-13 | Overload(bit7) + Power(15bit, 現在電力W) |

### 暗号化

**不要** — Plug Mini は Lock 等と異なり、BLEコマンドに暗号化キーは不要。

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
| bleak | ✗ 未インストール | `pip install bleak` が必要 |

## 5. CLI ツール設計案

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

## 6. 結論

- **技術的に実現可能**。公式BLE APIが公開されており、暗号化不要で比較的シンプル
- **bleak** 1パッケージで BLEスキャン・接続・コマンド送信がすべて可能
- **pySwitchbot** の `plug.py` が動作実績のある参考実装として利用可能
- 現環境のBluetooth/BlueZ/Pythonはすべて要件を満たしている
