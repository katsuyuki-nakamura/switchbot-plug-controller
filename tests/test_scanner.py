"""Tests for switchbot_plug.scanner module."""

from __future__ import annotations

from unittest.mock import AsyncMock, MagicMock, patch

import pytest

from switchbot_plug.protocol import COMPANY_ID, DEVICE_TYPE, SERVICE_UUID
from switchbot_plug.scanner import (
    PlugMiniDevice,
    _parse_power_state_from_adv,
    scan_plug_mini,
)


def _make_device(address: str, name: str | None = None) -> MagicMock:
    """Create a mock BLEDevice."""
    device = MagicMock()
    device.address = address
    device.name = name
    return device


def _make_adv(
    rssi: int = -50,
    manufacturer_data: dict[int, bytes] | None = None,
    service_data: dict[str, bytes] | None = None,
) -> MagicMock:
    """Create a mock AdvertisementData."""
    adv = MagicMock()
    adv.rssi = rssi
    adv.manufacturer_data = manufacturer_data or {}
    adv.service_data = service_data or {}
    return adv


def _plug_mini_mfr_data(power_on: bool = True) -> bytes:
    """Build manufacturer data bytes for a Plug Mini.

    Byte layout: [device_type, mac(6), seq, <unused>, power_state, ...]
    """
    power_byte = 0x80 if power_on else 0x00
    return bytes(
        [DEVICE_TYPE, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x01, 0x00, power_byte]
    )


# ─── PlugMiniDevice dataclass ──────────────────────────────────────


class TestPlugMiniDevice:
    """Test PlugMiniDevice dataclass."""

    def test_creation(self) -> None:
        dev = PlugMiniDevice(
            address="AA:BB:CC:DD:EE:FF", name="Plug", rssi=-45, is_on=True
        )
        assert dev.address == "AA:BB:CC:DD:EE:FF"
        assert dev.name == "Plug"
        assert dev.rssi == -45
        assert dev.is_on is True

    def test_creation_with_none(self) -> None:
        dev = PlugMiniDevice(
            address="AA:BB:CC:DD:EE:FF", name=None, rssi=-80, is_on=None
        )
        assert dev.name is None
        assert dev.is_on is None


# ─── _parse_power_state_from_adv ──────────────────────────────────


class TestParsePowerState:
    """Test power state parsing from advertisement data."""

    def test_power_on(self) -> None:
        adv = _make_adv(manufacturer_data={COMPANY_ID: _plug_mini_mfr_data(True)})
        assert _parse_power_state_from_adv(adv) is True

    def test_power_off(self) -> None:
        adv = _make_adv(manufacturer_data={COMPANY_ID: _plug_mini_mfr_data(False)})
        assert _parse_power_state_from_adv(adv) is False

    def test_no_manufacturer_data(self) -> None:
        adv = _make_adv(manufacturer_data={})
        assert _parse_power_state_from_adv(adv) is None

    def test_wrong_company_id(self) -> None:
        adv = _make_adv(manufacturer_data={0x1234: _plug_mini_mfr_data(True)})
        assert _parse_power_state_from_adv(adv) is None

    def test_short_manufacturer_data(self) -> None:
        adv = _make_adv(manufacturer_data={COMPANY_ID: bytes([DEVICE_TYPE])})
        assert _parse_power_state_from_adv(adv) is None

    def test_wrong_device_type(self) -> None:
        data = bytearray(_plug_mini_mfr_data(True))
        data[0] = 0x01  # wrong device type
        adv = _make_adv(manufacturer_data={COMPANY_ID: bytes(data)})
        assert _parse_power_state_from_adv(adv) is None

    def test_unknown_power_byte(self) -> None:
        data = bytearray(_plug_mini_mfr_data(True))
        data[9] = 0x40  # unknown value
        adv = _make_adv(manufacturer_data={COMPANY_ID: bytes(data)})
        assert _parse_power_state_from_adv(adv) is None

    def test_none_manufacturer_data(self) -> None:
        adv = MagicMock()
        adv.manufacturer_data = None
        assert _parse_power_state_from_adv(adv) is None


# ─── scan_plug_mini ───────────────────────────────────────────────


class TestScanPlugMini:
    """Test BLE scanning for Plug Mini devices."""

    @pytest.fixture()
    def mock_scanner(self) -> AsyncMock:
        """Patch BleakScanner.discover."""
        with patch(
            "switchbot_plug.scanner.BleakScanner.discover", new_callable=AsyncMock
        ) as mock:
            yield mock

    async def test_discover_plug_mini(self, mock_scanner: AsyncMock) -> None:
        """Should detect a Plug Mini device."""
        device = _make_device("AA:BB:CC:DD:EE:FF", "SwitchBot Plug")
        adv = _make_adv(
            rssi=-45,
            manufacturer_data={COMPANY_ID: _plug_mini_mfr_data(True)},
        )
        mock_scanner.return_value = {"AA:BB:CC:DD:EE:FF": (device, adv)}

        result = await scan_plug_mini(timeout=3.0)

        assert len(result) == 1
        assert result[0].address == "AA:BB:CC:DD:EE:FF"
        assert result[0].name == "SwitchBot Plug"
        assert result[0].rssi == -45
        assert result[0].is_on is True
        mock_scanner.assert_called_once_with(timeout=3.0, return_adv=True)

    async def test_discover_multiple_devices(self, mock_scanner: AsyncMock) -> None:
        """Should detect multiple Plug Mini devices sorted by RSSI."""
        dev1 = _make_device("11:11:11:11:11:11", "Plug1")
        adv1 = _make_adv(
            rssi=-70,
            manufacturer_data={COMPANY_ID: _plug_mini_mfr_data(True)},
        )
        dev2 = _make_device("22:22:22:22:22:22", "Plug2")
        adv2 = _make_adv(
            rssi=-30,
            manufacturer_data={COMPANY_ID: _plug_mini_mfr_data(False)},
        )
        mock_scanner.return_value = {
            "11:11:11:11:11:11": (dev1, adv1),
            "22:22:22:22:22:22": (dev2, adv2),
        }

        result = await scan_plug_mini()

        assert len(result) == 2
        # Sorted by RSSI (strongest first)
        assert result[0].address == "22:22:22:22:22:22"
        assert result[0].rssi == -30
        assert result[1].address == "11:11:11:11:11:11"
        assert result[1].rssi == -70

    async def test_filter_non_plug_mini(self, mock_scanner: AsyncMock) -> None:
        """Should exclude non-Plug Mini devices."""
        # Plug Mini
        plug_dev = _make_device("AA:BB:CC:DD:EE:FF", "Plug")
        plug_adv = _make_adv(
            rssi=-50,
            manufacturer_data={COMPANY_ID: _plug_mini_mfr_data(True)},
        )
        # Other BLE device
        other_dev = _make_device("11:22:33:44:55:66", "Other")
        other_adv = _make_adv(
            rssi=-60,
            manufacturer_data={0x1234: bytes([0x01, 0x02])},
        )
        mock_scanner.return_value = {
            "AA:BB:CC:DD:EE:FF": (plug_dev, plug_adv),
            "11:22:33:44:55:66": (other_dev, other_adv),
        }

        result = await scan_plug_mini()

        assert len(result) == 1
        assert result[0].address == "AA:BB:CC:DD:EE:FF"

    async def test_no_devices_found(self, mock_scanner: AsyncMock) -> None:
        """Should return empty list when no devices found."""
        mock_scanner.return_value = {}

        result = await scan_plug_mini()

        assert result == []

    async def test_no_plug_mini_found(self, mock_scanner: AsyncMock) -> None:
        """Should return empty list when no Plug Mini devices found."""
        other_dev = _make_device("11:22:33:44:55:66", "Other")
        other_adv = _make_adv(manufacturer_data={0x1234: bytes([0x01])})
        mock_scanner.return_value = {"11:22:33:44:55:66": (other_dev, other_adv)}

        result = await scan_plug_mini()

        assert result == []

    async def test_timeout_passed_to_scanner(self, mock_scanner: AsyncMock) -> None:
        """Should pass timeout to BleakScanner.discover."""
        mock_scanner.return_value = {}

        await scan_plug_mini(timeout=10.0)

        mock_scanner.assert_called_once_with(timeout=10.0, return_adv=True)

    async def test_plug_mini_with_service_data(self, mock_scanner: AsyncMock) -> None:
        """Should detect Plug Mini via Service Data."""
        device = _make_device("AA:BB:CC:DD:EE:FF", "Plug")
        adv = _make_adv(
            rssi=-55,
            service_data={SERVICE_UUID: bytes([DEVICE_TYPE, 0x00])},
        )
        mock_scanner.return_value = {"AA:BB:CC:DD:EE:FF": (device, adv)}

        result = await scan_plug_mini()

        assert len(result) == 1
        assert result[0].address == "AA:BB:CC:DD:EE:FF"
        # No manufacturer data → power state unknown
        assert result[0].is_on is None
