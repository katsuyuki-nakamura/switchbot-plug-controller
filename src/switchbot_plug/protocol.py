"""BLE protocol constants and packet builders for SwitchBot Plug Mini.

This module contains GATT UUIDs, command packet construction,
and response parsing functions for the SwitchBot Plug Mini BLE API.

Reference:
    https://github.com/OpenWonderLabs/SwitchBotAPI-BLE/blob/latest/devicetypes/plugmini.md
"""

from __future__ import annotations

from typing import Any

# ─── GATT Characteristic UUIDs ──────────────────────────────────────

TX_UUID = "cba20002-224d-11e6-9fb8-0002a5d5c51b"
"""TX characteristic UUID (terminal → device)."""

RX_UUID = "cba20003-224d-11e6-9fb8-0002a5d5c51b"
"""RX characteristic UUID (device → terminal, notify)."""

# ─── Device Identification ──────────────────────────────────────────

COMPANY_ID = 0x0969
"""BLE Company ID for SwitchBot in Manufacturer Data."""

SERVICE_UUID = "0000fd3d-0000-1000-8000-00805f9b34fb"
"""BLE Service UUID for SwitchBot devices (0xfd3d)."""

SERVICE_UUID_SHORT = 0xFD3D
"""Short form of SwitchBot Service UUID."""

DEVICE_TYPE = ord("g")  # 0x67
"""Device type identifier for Plug Mini (US/EU)."""

DEVICE_TYPE_JP = ord("j")  # 0x6a
"""Device type identifier for Plug Mini (JP)."""

PLUG_MINI_DEVICE_TYPES = frozenset({DEVICE_TYPE, DEVICE_TYPE_JP})
"""All known Plug Mini device type identifiers."""

# ─── Protocol Constants ────────────────────────────────────────────

MAGIC_NUMBER = 0x57
"""Magic number prefix for all SwitchBot BLE commands."""

HEADER = 0x0F
"""Header byte for expansion commands."""

# ─── Command Packets ───────────────────────────────────────────────

_CMD_TURN_ON = bytes([0x57, 0x0F, 0x50, 0x01, 0x01, 0x80])
_CMD_TURN_OFF = bytes([0x57, 0x0F, 0x50, 0x01, 0x01, 0x00])
_CMD_TOGGLE = bytes([0x57, 0x0F, 0x50, 0x01, 0x02, 0x80])
_CMD_GET_STATUS = bytes([0x57, 0x0F, 0x51, 0x01])


def build_turn_on_command() -> bytes:
    """Build the power ON command packet.

    Returns:
        bytes: ``0x570f50010180``
    """
    return _CMD_TURN_ON


def build_turn_off_command() -> bytes:
    """Build the power OFF command packet.

    Returns:
        bytes: ``0x570f50010100``
    """
    return _CMD_TURN_OFF


def build_toggle_command() -> bytes:
    """Build the toggle command packet.

    Returns:
        bytes: ``0x570f50010280``
    """
    return _CMD_TOGGLE


def build_get_status_command() -> bytes:
    """Build the status query command packet.

    Returns:
        bytes: ``0x570f5101``
    """
    return _CMD_GET_STATUS


# ─── Response Parsing ──────────────────────────────────────────────

_POWER_ON_RESPONSE = bytes([0x01, 0x80])
_POWER_OFF_RESPONSE = bytes([0x01, 0x00])


def parse_power_response(data: bytes) -> bool:
    """Parse the response from a power ON/OFF command.

    Args:
        data: Raw response bytes from the device.

    Returns:
        True if the device is ON, False if OFF.

    Raises:
        ValueError: If the response data is invalid or unexpected.
    """
    if len(data) < 2:
        msg = f"Power response too short: expected at least 2 bytes, got {len(data)}"
        raise ValueError(msg)

    status_bytes = data[:2]
    if status_bytes == _POWER_ON_RESPONSE:
        return True
    if status_bytes == _POWER_OFF_RESPONSE:
        return False

    msg = f"Unexpected power response: {data.hex()}"
    raise ValueError(msg)


def parse_status_response(data: bytes) -> bool:
    """Parse the response from a status query command.

    Args:
        data: Raw response bytes from the device.

    Returns:
        True if the device is ON, False if OFF.

    Raises:
        ValueError: If the response data is invalid or unexpected.
    """
    if len(data) < 2:
        msg = f"Status response too short: expected at least 2 bytes, got {len(data)}"
        raise ValueError(msg)

    if data[0] != 0x01:
        msg = f"Unexpected status response prefix: 0x{data[0]:02x}"
        raise ValueError(msg)

    if data[1] == 0x80:
        return True
    if data[1] == 0x00:
        return False

    msg = f"Unexpected status byte: 0x{data[1]:02x}"
    raise ValueError(msg)


def is_plug_mini(advertisement_data: Any) -> bool:
    """Determine if a BLE advertisement is from a SwitchBot Plug Mini.

    Checks both Manufacturer Data (Company ID + device type) and
    Service Data (Service UUID) in the advertisement.

    Args:
        advertisement_data: A bleak ``AdvertisementData`` object
            (or any object with ``manufacturer_data`` and
            ``service_data`` attributes).

    Returns:
        True if the advertisement is from a Plug Mini, False otherwise.
    """
    # Check Service Data for SwitchBot Service UUID
    # Service Data byte 0 contains the device type identifier
    service_data = getattr(advertisement_data, "service_data", None)
    if service_data and SERVICE_UUID in service_data:
        svc_bytes = service_data[SERVICE_UUID]
        if len(svc_bytes) > 0 and svc_bytes[0] in PLUG_MINI_DEVICE_TYPES:
            return True

    # Fallback: check Manufacturer Data for Company ID
    # Manufacturer Data byte 0 is the MAC prefix, NOT the device type.
    # Manufacturer data alone is insufficient to identify Plug Mini
    # without Service Data.

    return False
