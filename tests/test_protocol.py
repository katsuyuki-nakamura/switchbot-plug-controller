"""Tests for switchbot_plug.protocol module."""

from __future__ import annotations

from unittest.mock import MagicMock

import pytest

from switchbot_plug.protocol import (
    COMPANY_ID,
    DEVICE_TYPE,
    HEADER,
    MAGIC_NUMBER,
    RX_UUID,
    SERVICE_UUID,
    SERVICE_UUID_SHORT,
    TX_UUID,
    build_get_status_command,
    build_toggle_command,
    build_turn_off_command,
    build_turn_on_command,
    is_plug_mini,
    parse_power_response,
    parse_status_response,
)

# ─── Constants ──────────────────────────────────────────────────────


class TestConstants:
    """Test BLE protocol constants."""

    def test_tx_uuid(self) -> None:
        assert TX_UUID == "cba20002-224d-11e6-9fb8-0002a5d5c51b"

    def test_rx_uuid(self) -> None:
        assert RX_UUID == "cba20003-224d-11e6-9fb8-0002a5d5c51b"

    def test_company_id(self) -> None:
        assert COMPANY_ID == 0x0969

    def test_service_uuid_short(self) -> None:
        assert SERVICE_UUID_SHORT == 0xFD3D

    def test_device_type(self) -> None:
        assert DEVICE_TYPE == 0x67  # ord('g')

    def test_magic_number(self) -> None:
        assert MAGIC_NUMBER == 0x57

    def test_header(self) -> None:
        assert HEADER == 0x0F


# ─── Command Packets ───────────────────────────────────────────────


class TestBuildCommands:
    """Test command packet building functions."""

    def test_turn_on_command(self) -> None:
        cmd = build_turn_on_command()
        assert cmd == bytes.fromhex("570f50010180")

    def test_turn_off_command(self) -> None:
        cmd = build_turn_off_command()
        assert cmd == bytes.fromhex("570f50010100")

    def test_toggle_command(self) -> None:
        cmd = build_toggle_command()
        assert cmd == bytes.fromhex("570f50010280")

    def test_get_status_command(self) -> None:
        cmd = build_get_status_command()
        assert cmd == bytes.fromhex("570f5101")

    def test_commands_return_bytes(self) -> None:
        """All command builders must return bytes."""
        assert isinstance(build_turn_on_command(), bytes)
        assert isinstance(build_turn_off_command(), bytes)
        assert isinstance(build_toggle_command(), bytes)
        assert isinstance(build_get_status_command(), bytes)

    def test_commands_start_with_magic_and_header(self) -> None:
        """All commands must start with magic number + header."""
        for cmd in [
            build_turn_on_command(),
            build_turn_off_command(),
            build_toggle_command(),
            build_get_status_command(),
        ]:
            assert cmd[0] == MAGIC_NUMBER
            assert cmd[1] == HEADER


# ─── Power Response Parsing ────────────────────────────────────────


class TestParsePowerResponse:
    """Test power command response parsing."""

    def test_power_on_response(self) -> None:
        assert parse_power_response(bytes([0x01, 0x80])) is True

    def test_power_off_response(self) -> None:
        assert parse_power_response(bytes([0x01, 0x00])) is False

    def test_power_response_with_extra_bytes(self) -> None:
        """Extra trailing bytes should not affect parsing."""
        assert parse_power_response(bytes([0x01, 0x80, 0xFF, 0xFF])) is True
        assert parse_power_response(bytes([0x01, 0x00, 0xFF, 0xFF])) is False

    def test_power_response_too_short(self) -> None:
        with pytest.raises(ValueError, match="too short"):
            parse_power_response(bytes([0x01]))

    def test_power_response_empty(self) -> None:
        with pytest.raises(ValueError, match="too short"):
            parse_power_response(b"")

    def test_power_response_unexpected_data(self) -> None:
        with pytest.raises(ValueError, match="Unexpected power response"):
            parse_power_response(bytes([0x02, 0x80]))

    def test_power_response_unexpected_status(self) -> None:
        with pytest.raises(ValueError, match="Unexpected power response"):
            parse_power_response(bytes([0x01, 0x40]))


# ─── Status Response Parsing ──────────────────────────────────────


class TestParseStatusResponse:
    """Test status query response parsing."""

    def test_status_on(self) -> None:
        assert parse_status_response(bytes([0x01, 0x80])) is True

    def test_status_off(self) -> None:
        assert parse_status_response(bytes([0x01, 0x00])) is False

    def test_status_with_extra_bytes(self) -> None:
        """Extra trailing bytes should not affect parsing."""
        assert parse_status_response(bytes([0x01, 0x80, 0xAA])) is True

    def test_status_too_short(self) -> None:
        with pytest.raises(ValueError, match="too short"):
            parse_status_response(bytes([0x01]))

    def test_status_empty(self) -> None:
        with pytest.raises(ValueError, match="too short"):
            parse_status_response(b"")

    def test_status_wrong_prefix(self) -> None:
        with pytest.raises(ValueError, match="Unexpected status response prefix"):
            parse_status_response(bytes([0x02, 0x80]))

    def test_status_unexpected_value(self) -> None:
        with pytest.raises(ValueError, match="Unexpected status byte"):
            parse_status_response(bytes([0x01, 0x40]))


# ─── Plug Mini Detection ──────────────────────────────────────────


class TestIsPlugMini:
    """Test Plug Mini advertisement detection."""

    def _make_adv(
        self,
        manufacturer_data: dict[int, bytes] | None = None,
        service_data: dict[str, bytes] | None = None,
    ) -> MagicMock:
        """Create a mock AdvertisementData."""
        adv = MagicMock()
        adv.manufacturer_data = manufacturer_data or {}
        adv.service_data = service_data or {}
        return adv

    def test_plug_mini_by_manufacturer_data(self) -> None:
        """Detect Plug Mini via Manufacturer Data with Company ID + device type."""
        adv = self._make_adv(
            manufacturer_data={COMPANY_ID: bytes([DEVICE_TYPE, 0x00, 0x01, 0x02])}
        )
        assert is_plug_mini(adv) is True

    def test_plug_mini_by_service_data(self) -> None:
        """Detect Plug Mini via Service Data with Service UUID + device type."""
        adv = self._make_adv(
            service_data={SERVICE_UUID: bytes([DEVICE_TYPE, 0x00, 0x01])}
        )
        assert is_plug_mini(adv) is True

    def test_plug_mini_by_both(self) -> None:
        """Detect when both manufacturer and service data are present."""
        adv = self._make_adv(
            manufacturer_data={COMPANY_ID: bytes([DEVICE_TYPE, 0x00])},
            service_data={SERVICE_UUID: bytes([DEVICE_TYPE, 0x00])},
        )
        assert is_plug_mini(adv) is True

    def test_not_plug_mini_wrong_company_id(self) -> None:
        adv = self._make_adv(
            manufacturer_data={0x1234: bytes([DEVICE_TYPE, 0x00])}
        )
        assert is_plug_mini(adv) is False

    def test_not_plug_mini_wrong_device_type(self) -> None:
        adv = self._make_adv(
            manufacturer_data={COMPANY_ID: bytes([0x01, 0x00])}
        )
        assert is_plug_mini(adv) is False

    def test_not_plug_mini_empty_manufacturer_data(self) -> None:
        adv = self._make_adv(
            manufacturer_data={COMPANY_ID: b""}
        )
        assert is_plug_mini(adv) is False

    def test_not_plug_mini_no_data(self) -> None:
        adv = self._make_adv()
        assert is_plug_mini(adv) is False

    def test_not_plug_mini_wrong_service_uuid(self) -> None:
        adv = self._make_adv(
            service_data={"00001800-0000-1000-8000-00805f9b34fb": bytes([DEVICE_TYPE])}
        )
        assert is_plug_mini(adv) is False

    def test_not_plug_mini_wrong_service_device_type(self) -> None:
        adv = self._make_adv(
            service_data={SERVICE_UUID: bytes([0x01])}
        )
        assert is_plug_mini(adv) is False

    def test_object_without_attributes(self) -> None:
        """Should handle objects missing expected attributes gracefully."""
        assert is_plug_mini(object()) is False

    def test_none_attributes(self) -> None:
        """Should handle None manufacturer/service data."""
        adv = MagicMock()
        adv.manufacturer_data = None
        adv.service_data = None
        assert is_plug_mini(adv) is False
