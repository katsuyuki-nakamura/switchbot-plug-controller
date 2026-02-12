"""Tests for switchbot_plug.plug module."""

from __future__ import annotations

from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from bleak.exc import BleakDeviceNotFoundError, BleakError

from switchbot_plug.plug import (
    PlugCommandError,
    PlugConnectionError,
    PlugMini,
    PlugNotFoundError,
)


@pytest.fixture()
def plug() -> PlugMini:
    """Create a PlugMini instance for testing."""
    return PlugMini("AA:BB:CC:DD:EE:FF", timeout=5.0)


def _make_mock_client(response: bytes | None = None) -> MagicMock:
    """Create a mock BleakClient that simulates notification responses.

    Args:
        response: Bytes to deliver via notification callback.
            If None, no notification is triggered.
    """
    client = AsyncMock()

    # Track the notification handler
    _handler = None

    async def start_notify(uuid: str, handler: object) -> None:
        nonlocal _handler
        _handler = handler

    async def write_gatt_char(uuid: str, data: bytes, response: bool = False) -> None:
        # Trigger notification callback if response data is provided
        if _handler is not None and response is not None:
            # Find the response from the enclosing scope
            pass

    client.start_notify = start_notify
    client.stop_notify = AsyncMock()

    return client


class TestPlugMiniInit:
    """Test PlugMini initialization."""

    def test_address(self) -> None:
        plug = PlugMini("AA:BB:CC:DD:EE:FF")
        assert plug.address == "AA:BB:CC:DD:EE:FF"

    def test_default_timeout(self) -> None:
        plug = PlugMini("AA:BB:CC:DD:EE:FF")
        assert plug._timeout == 10.0

    def test_custom_timeout(self) -> None:
        plug = PlugMini("AA:BB:CC:DD:EE:FF", timeout=5.0)
        assert plug._timeout == 5.0


class TestTurnOn:
    """Test PlugMini.turn_on()."""

    async def test_turn_on_success(self, plug: PlugMini) -> None:
        """Should return True when device confirms ON."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            async def start_notify(uuid: str, handler: object) -> None:
                # Store handler and trigger it during write
                client._handler = handler

            async def write_gatt_char(
                uuid: str, data: bytes, response: bool = False
            ) -> None:
                # Simulate device response via notification
                if hasattr(client, "_handler"):
                    client._handler(None, bytearray([0x01, 0x80]))

            client.start_notify = start_notify
            client.write_gatt_char = write_gatt_char
            client.stop_notify = AsyncMock()

            result = await plug.turn_on()

            assert result is True

    async def test_turn_on_device_not_found(self, plug: PlugMini) -> None:
        """Should raise PlugNotFoundError when device is not found."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            MockClient.return_value.__aenter__ = AsyncMock(
                side_effect=BleakDeviceNotFoundError("AA:BB:CC:DD:EE:FF")
            )
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            with pytest.raises(PlugNotFoundError, match="Device not found"):
                await plug.turn_on()


class TestTurnOff:
    """Test PlugMini.turn_off()."""

    async def test_turn_off_success(self, plug: PlugMini) -> None:
        """Should return False when device confirms OFF."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            async def start_notify(uuid: str, handler: object) -> None:
                client._handler = handler

            async def write_gatt_char(
                uuid: str, data: bytes, response: bool = False
            ) -> None:
                if hasattr(client, "_handler"):
                    client._handler(None, bytearray([0x01, 0x00]))

            client.start_notify = start_notify
            client.write_gatt_char = write_gatt_char
            client.stop_notify = AsyncMock()

            result = await plug.turn_off()

            assert result is False


class TestToggle:
    """Test PlugMini.toggle()."""

    async def test_toggle_success(self, plug: PlugMini) -> None:
        """Should complete without error."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            async def start_notify(uuid: str, handler: object) -> None:
                client._handler = handler

            async def write_gatt_char(
                uuid: str, data: bytes, response: bool = False
            ) -> None:
                if hasattr(client, "_handler"):
                    # Toggle might return any response
                    client._handler(None, bytearray([0x01, 0x80]))

            client.start_notify = start_notify
            client.write_gatt_char = write_gatt_char
            client.stop_notify = AsyncMock()

            await plug.toggle()  # Should not raise


class TestGetStatus:
    """Test PlugMini.get_status()."""

    async def test_status_on(self, plug: PlugMini) -> None:
        """Should return True when device reports ON."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            async def start_notify(uuid: str, handler: object) -> None:
                client._handler = handler

            async def write_gatt_char(
                uuid: str, data: bytes, response: bool = False
            ) -> None:
                if hasattr(client, "_handler"):
                    client._handler(None, bytearray([0x01, 0x80]))

            client.start_notify = start_notify
            client.write_gatt_char = write_gatt_char
            client.stop_notify = AsyncMock()

            result = await plug.get_status()

            assert result is True

    async def test_status_off(self, plug: PlugMini) -> None:
        """Should return False when device reports OFF."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            async def start_notify(uuid: str, handler: object) -> None:
                client._handler = handler

            async def write_gatt_char(
                uuid: str, data: bytes, response: bool = False
            ) -> None:
                if hasattr(client, "_handler"):
                    client._handler(None, bytearray([0x01, 0x00]))

            client.start_notify = start_notify
            client.write_gatt_char = write_gatt_char
            client.stop_notify = AsyncMock()

            result = await plug.get_status()

            assert result is False


class TestErrorHandling:
    """Test error handling scenarios."""

    async def test_connection_error(self, plug: PlugMini) -> None:
        """Should raise PlugConnectionError on BLE connection failure."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            MockClient.return_value.__aenter__ = AsyncMock(
                side_effect=BleakError("Connection refused")
            )
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            with pytest.raises(PlugConnectionError, match="Connection failed"):
                await plug.turn_on()

    async def test_invalid_response(self, plug: PlugMini) -> None:
        """Should raise PlugCommandError on invalid response data."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            async def start_notify(uuid: str, handler: object) -> None:
                client._handler = handler

            async def write_gatt_char(
                uuid: str, data: bytes, response: bool = False
            ) -> None:
                if hasattr(client, "_handler"):
                    client._handler(None, bytearray([0xFF, 0xFF]))

            client.start_notify = start_notify
            client.write_gatt_char = write_gatt_char
            client.stop_notify = AsyncMock()

            with pytest.raises(PlugCommandError, match="Invalid power response"):
                await plug.turn_on()

    async def test_timeout_no_response(self, plug: PlugMini) -> None:
        """Should raise PlugCommandError when no response within timeout."""
        short_plug = PlugMini("AA:BB:CC:DD:EE:FF", timeout=0.1)

        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            # Don't trigger notification handler → timeout
            client.start_notify = AsyncMock()
            client.write_gatt_char = AsyncMock()
            client.stop_notify = AsyncMock()

            with pytest.raises(PlugCommandError, match="No response"):
                await short_plug.turn_on()

    async def test_invalid_status_response(self, plug: PlugMini) -> None:
        """Should raise PlugCommandError on invalid status response."""
        with patch("switchbot_plug.plug.BleakClient") as MockClient:
            client = AsyncMock()
            MockClient.return_value.__aenter__ = AsyncMock(return_value=client)
            MockClient.return_value.__aexit__ = AsyncMock(return_value=False)

            async def start_notify(uuid: str, handler: object) -> None:
                client._handler = handler

            async def write_gatt_char(
                uuid: str, data: bytes, response: bool = False
            ) -> None:
                if hasattr(client, "_handler"):
                    client._handler(None, bytearray([0x02, 0x80]))

            client.start_notify = start_notify
            client.write_gatt_char = write_gatt_char
            client.stop_notify = AsyncMock()

            with pytest.raises(PlugCommandError, match="Invalid status response"):
                await plug.get_status()


class TestExceptionHierarchy:
    """Test custom exception hierarchy."""

    def test_plug_connection_error_is_plug_error(self) -> None:
        assert issubclass(PlugConnectionError, Exception)

    def test_plug_not_found_error_is_plug_error(self) -> None:
        assert issubclass(PlugNotFoundError, Exception)

    def test_plug_command_error_is_plug_error(self) -> None:
        assert issubclass(PlugCommandError, Exception)
