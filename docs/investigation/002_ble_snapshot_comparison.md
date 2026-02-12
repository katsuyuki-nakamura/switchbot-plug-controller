# BLE スナップショット比較: アプリ登録前後

対象デバイス: `0C:4E:A0:33:8F:26` (SwitchBot Plug Mini JP)

---

## 1. 登録前 (2026-02-12)

### アドバタイズデータ

| 項目 | 値 |
|---|---|
| Name | None（未設定） |
| RSSI | -54 |
| Service UUIDs | （空） |

#### Manufacturer Data [0x0969] — 12 bytes

```
0c4ea0338f26 82 80 0000 0123
```

| Byte | Hex | Dec | 意味 |
|---|---|---|---|
| 0 | 0x0c | 12 | MAC[0] |
| 1 | 0x4e | 78 | MAC[1] |
| 2 | 0xa0 | 160 | MAC[2] |
| 3 | 0x33 | 51 | MAC[3] |
| 4 | 0x8f | 143 | MAC[4] |
| 5 | 0x26 | 38 | MAC[5] |
| 6 | 0x82 | 130 | Sequence Number |
| 7 | 0x80 | 128 | 電源状態 (0x80=ON) |
| 8 | 0x00 | 0 | delay=0, timer=0, sync=0 |
| 9 | 0x00 | 0 | WiFi RSSI |
| 10 | 0x01 | 1 | Overload/Power MSB |
| 11 | 0x23 | 35 | Power LSB |

#### Service Data [0000fd3d-...] — 3 bytes

```
6a 00 64
```

| Byte | Hex | Dec | 意味 |
|---|---|---|---|
| 0 | 0x6a | 106 | デバイスタイプ 'j' (Plug Mini JP) |
| 1 | 0x00 | 0 | 不明 |
| 2 | 0x64 | 100 | 不明 (電池100%?) |

### GATT サービス

| サービス UUID | 説明 |
|---|---|
| 00001801-0000-1000-8000-00805f9b34fb | Generic Attribute Profile |
| cba20d00-224d-11e6-9fb8-0002a5d5c51b | SwitchBot 独自サービス |

#### Characteristics

| Characteristic UUID | プロパティ | 説明 |
|---|---|---|
| 00002a05-... | indicate | Service Changed |
| cba20003-... | notify | RX (デバイス→端末) |
| cba20002-... | write-without-response, write | TX (端末→デバイス) |

#### Descriptors

| Characteristic | Descriptor UUID | 値 |
|---|---|---|
| Service Changed | 00002902-... (CCCD) | 0x0200 |
| RX (notify) | 00002902-... (CCCD) | 0x0000 |

---

## 2. アプリ登録モード中 (電源ボタン2秒長押し後)

### アドバタイズデータ

| 項目 | 値 |
|---|---|
| Name | None（未設定） |
| RSSI | -46 |
| Service UUIDs | （空） |

#### Manufacturer Data [0x0969] — 12 bytes

```
0c4ea0338f26 cf 80 0000 0122
```

| Byte | Hex | Dec | 意味 | 登録前との差異 |
|---|---|---|---|---|
| 0 | 0x0c | 12 | MAC[0] | — |
| 1 | 0x4e | 78 | MAC[1] | — |
| 2 | 0xa0 | 160 | MAC[2] | — |
| 3 | 0x33 | 51 | MAC[3] | — |
| 4 | 0x8f | 143 | MAC[4] | — |
| 5 | 0x26 | 38 | MAC[5] | — |
| 6 | 0xcf | 207 | Sequence Number | **変化** (0x82→0xcf) |
| 7 | 0x80 | 128 | 電源状態 (0x80=ON) | — |
| 8 | 0x00 | 0 | delay=0, timer=0, sync=0 | — |
| 9 | 0x00 | 0 | WiFi RSSI | — |
| 10 | 0x01 | 1 | Overload/Power MSB | — |
| 11 | 0x22 | 34 | Power LSB | 微変 (0x23→0x22) |

#### Service Data [0000fd3d-...] — 3 bytes

```
4a 00 64
```

| Byte | Hex | Dec | 意味 | 登録前との差異 |
|---|---|---|---|---|
| 0 | 0x4a | 74 | デバイスタイプ **'J'** | **⚠️ 変化** (0x6a 'j' → 0x4a 'J') |
| 1 | 0x00 | 0 | 不明 | — |
| 2 | 0x64 | 100 | 不明 | — |

### GATT サービス

| サービス UUID | 説明 |
|---|---|
| 00001801-0000-1000-8000-00805f9b34fb | Generic Attribute Profile |
| cba20d00-224d-11e6-9fb8-0002a5d5c51b | SwitchBot 独自サービス |

#### Characteristics — 変化なし

| Characteristic UUID | プロパティ | 説明 |
|---|---|---|
| 00002a05-... | indicate | Service Changed |
| cba20003-... | notify | RX (デバイス→端末) |
| cba20002-... | write-without-response, write | TX (端末→デバイス) |

#### Descriptors — 変化なし

| Characteristic | Descriptor UUID | 値 |
|---|---|---|
| Service Changed | 00002902-... (CCCD) | 0x0200 |
| RX (notify) | 00002902-... (CCCD) | 0x0000 |

---

## 3. アプリ登録後

### アドバタイズデータ

| 項目 | 値 |
|---|---|
| Name | None（未設定） |
| RSSI | -54 |
| Service UUIDs | （空） |

#### Manufacturer Data [0x0969] — 12 bytes

```
0c4ea0338f26 9f 80 10 3f 0122
```

| Byte | Hex | Dec | 意味 | 登録前との差異 |
|---|---|---|---|---|
| 0 | 0x0c | 12 | MAC[0] | — |
| 1 | 0x4e | 78 | MAC[1] | — |
| 2 | 0xa0 | 160 | MAC[2] | — |
| 3 | 0x33 | 51 | MAC[3] | — |
| 4 | 0x8f | 143 | MAC[4] | — |
| 5 | 0x26 | 38 | MAC[5] | — |
| 6 | 0x9f | 159 | Sequence Number | 変動（常時） |
| 7 | 0x80 | 128 | 電源状態 (0x80=ON) | — |
| 8 | 0x10 | 16 | delay=0, timer=0, **sync=1** | **⚠️ 変化** (0x00→0x10) UTC時刻同期済み |
| 9 | 0x3f | 63 | WiFi RSSI | **⚠️ 変化** (0x00→0x3f) WiFi接続あり |
| 10 | 0x01 | 1 | Overload/Power MSB | — |
| 11 | 0x22 | 34 | Power LSB | — |

#### Service Data [0000fd3d-...] — 3 bytes

```
6a 00 64
```

| Byte | Hex | Dec | 意味 | 登録前との差異 |
|---|---|---|---|---|
| 0 | 0x6a | 106 | デバイスタイプ 'j' (Plug Mini JP) | 'j' に戻った（登録モード中は 'J'） |
| 1 | 0x00 | 0 | 不明 | — |
| 2 | 0x64 | 100 | 不明 | — |

### GATT サービス — 変化なし

| サービス UUID | 説明 |
|---|---|
| cba20d00-224d-11e6-9fb8-0002a5d5c51b | SwitchBot 独自サービス |
| 00001801-0000-1000-8000-00805f9b34fb | Generic Attribute Profile |

#### Characteristics — 変化なし

| Characteristic UUID | プロパティ | 説明 |
|---|---|---|
| cba20003-... | notify | RX (デバイス→端末) |
| cba20002-... | write-without-response, write | TX (端末→デバイス) |
| 00002a05-... | indicate | Service Changed |

#### Descriptors

| Characteristic | Descriptor UUID | 値 | 登録前との差異 |
|---|---|---|---|
| RX (notify) | 00002902-... (CCCD) | **0x0100** | **⚠️ 変化** (0x0000→0x0100) Notify有効化 |
| Service Changed | 00002902-... (CCCD) | 0x0200 | — |

### 操作テスト

BLE 経由での操作は **アプリ登録後も引き続き可能**。

```
Status query: 0x570f5101 → Response: 0x0180 (ON)
```

---

## 4. 差分サマリー

### 登録前 → 登録モード中 → 登録後 の変化

| 項目 | 登録前 | 登録モード中 | 登録後 | 備考 |
|---|---|---|---|---|
| Service Data byte[0] | 0x6a (`j`) | **0x4a (`J`)** | 0x6a (`j`) | 登録モード中のみ大文字に変化 |
| Mfr byte[8] (flags) | 0x00 | 0x00 | **0x10** | UTC 時刻同期フラグが立った |
| Mfr byte[9] (WiFi RSSI) | 0x00 | 0x00 | **0x3f** | WiFi 接続が確立された |
| RX CCCD (notify) | 0x0000 | 0x0000 | **0x0100** | アプリが Notify を有効化した |
| GATT サービス構造 | — | 変化なし | 変化なし | サービス・特性の追加削除なし |
| BLE コマンド操作 | 可能 | — | **可能** | 認証なしで引き続き操作可能 |

### 結論

1. **アプリ登録モード中**: Service Data のデバイスタイプが `j` → `J` に変わる（大文字＝ペアリング待ち状態のシグナル）
2. **アプリ登録後**: WiFi 接続・UTC 同期が行われるが、**BLE レベルのセキュリティ変更はなし**
3. **GATT サービス構造は全フェーズで完全に同一** — 認証用の新しいサービスや特性は一切追加されない
4. **アプリ登録後も BLE 経由の認証なし操作が可能** — セキュリティポリシーに変化なし
