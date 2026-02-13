# switchbot-plug-controller

SwitchBot Plug Mini を BLE（Bluetooth Low Energy）経由で Ubuntu Linux コンソールから操作する CLI ツールです。

## 特徴

- **BLE 直接通信** — SwitchBot クラウドやハブを経由せず、BLE で直接デバイスを制御
- **暗号化不要** — Plug Mini は BLE コマンドに暗号化キーが不要
- **Linux 対応** — BlueZ + D-Bus バックエンドで Linux 環境に特化
- **シンプルな CLI** — scan / on / off / toggle / status の 5 コマンド

## 動作要件

| 項目 | 要件 |
|---|---|
| OS | Linux（Ubuntu 推奨） |
| Python | 3.10 以上 |
| BlueZ | 5.55 以上 |
| Bluetooth | BLE 対応アダプタ |

## インストール

### 方法 A: pipx でグローバルインストール（推奨）

仮想環境を意識せず、どこからでも `switchbot-plug` コマンドを使えます。

```bash
# pipx がなければ先にインストール
pip install --user pipx
pipx ensurepath   # PATH に追加（初回のみ・シェル再起動が必要）

# switchbot-plug をインストール
pipx install git+https://github.com/shm-emu-ivi-cloudconnection/switchbot-plug-controller.git
```

ローカルのソースから入れる場合（開発中の変更をそのまま反映）：

```bash
git clone https://github.com/shm-emu-ivi-cloudconnection/switchbot-plug-controller.git
cd switchbot-plug-controller
pipx install -e .
```

### 方法 B: venv + pip でインストール

```bash
git clone https://github.com/shm-emu-ivi-cloudconnection/switchbot-plug-controller.git
cd switchbot-plug-controller
python3 -m venv .venv
source .venv/bin/activate
pip install -e .
```

> **注意**: この方法では `source .venv/bin/activate` で仮想環境を有効化した状態でのみコマンドが使えます。

### BLE 権限の設定

BLE スキャンには権限が必要です。以下のいずれかを実行してください：

```bash
# 方法1: bluetooth グループにユーザーを追加（推奨・再ログイン必要）
sudo usermod -aG bluetooth $USER

# 方法2: sudo で実行
sudo switchbot-plug scan
```

## 使い方

### デバイスのスキャン

周囲の SwitchBot Plug Mini を検出します。

```bash
switchbot-plug scan
```

出力例：
```
アドレス             名前                  RSSI 状態
-------------------------------------------------------
AA:BB:CC:DD:EE:FF    SwitchBot Plug        -45  ON
11:22:33:44:55:66    SwitchBot Plug        -70  OFF
```

スキャンタイムアウトを指定できます（デフォルト: 5秒）：

```bash
switchbot-plug scan --timeout 10
```

### 電源 ON

```bash
switchbot-plug on --addr AA:BB:CC:DD:EE:FF
# ✓ 電源をONにしました (AA:BB:CC:DD:EE:FF)
```

### 電源 OFF

```bash
switchbot-plug off --addr AA:BB:CC:DD:EE:FF
# ✓ 電源をOFFにしました (AA:BB:CC:DD:EE:FF)
```

### 電源トグル

```bash
switchbot-plug toggle --addr AA:BB:CC:DD:EE:FF
# ✓ 電源をトグルしました (AA:BB:CC:DD:EE:FF)
```

### 電源状態の取得

```bash
switchbot-plug status --addr AA:BB:CC:DD:EE:FF
# 電源状態: ON (AA:BB:CC:DD:EE:FF)
```

## 開発ガイド

### 環境セットアップ

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -e ".[dev]"
```

### テスト

```bash
# 全テスト実行
pytest

# カバレッジ付き
pytest --cov=switchbot_plug --cov-report=term-missing

# リント
ruff check src/ tests/

# 型チェック
mypy src/
```

すべてのテストは BLE デバイスのモックを使用しているため、実デバイスなしで実行可能です。

## アーキテクチャ

```
switchbot-plug-controller/
├── src/
│   └── switchbot_plug/
│       ├── __init__.py       # パッケージ初期化
│       ├── cli.py            # CLI エントリポイント (click)
│       ├── scanner.py        # BLE スキャン・Plug Mini 検出
│       ├── plug.py           # Plug Mini BLE 通信コア
│       └── protocol.py       # BLE プロトコル定数・パケット構築
├── tests/                    # pytest テスト
├── pyproject.toml            # プロジェクト定義・依存関係
└── docs/
    └── investigation/        # 調査結果
```

### モジュール依存関係

```
cli.py ──→ scanner.py ──→ protocol.py
  │                            ↑
  └──→ plug.py ────────────────┘
               ↕
         bleak (BLE)
```

- **protocol.py** — GATT UUID・コマンドパケット構築・レスポンス解析（bleak 非依存）
- **scanner.py** — `BleakScanner` を使った Plug Mini デバイス検出
- **plug.py** — `BleakClient` を使った BLE 通信コア（ON/OFF/トグル/状態取得）
- **cli.py** — Click ベースの CLI（asyncio.run で非同期関数を呼び出し）

## 参考資料

- [SwitchBot BLE API（公式）](https://github.com/OpenWonderLabs/SwitchBotAPI-BLE)
- [Plug Mini 仕様](https://github.com/OpenWonderLabs/SwitchBotAPI-BLE/blob/latest/devicetypes/plugmini.md)
- [bleak（BLE ライブラリ）](https://github.com/hbldh/bleak)
- [pySwitchbot（参考実装）](https://github.com/sblibs/pySwitchbot)

## ライセンス

MIT
