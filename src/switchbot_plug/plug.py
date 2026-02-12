"""BLE communication core for SwitchBot Plug Mini.

Provides the PlugMini class for controlling a SwitchBot Plug Mini device
via BLE GATT characteristics.
"""

from __future__ import annotations

import asyncio
from typing import Any

from bleak import BleakClient
from bleak.exc import BleakDeviceNotFoundError, BleakError

from switchbot_plug.protocol import (
    RX_UUID,
    TX_UUID,
    build_get_status_command,
    build_toggle_command,
    build_turn_off_command,
    build_turn_on_command,
    parse_power_response,
    parse_status_response,
)

# ─── Custom Exceptions ─────────────────────────────────────────────


class PlugError(Exception):
    """Base exception for Plug Mini operations."""


class PlugConnectionError(PlugError):
    """Raised when BLE connection fails."""


class PlugNotFoundError(PlugError):
    """Raised when the Plug Mini device is not found."""


class PlugCommandError(PlugError):
    """Raised when a command fails or response is invalid."""


# ─── PlugMini Class ────────────────────────────────────────────────


class PlugMini:
    """BLE communication interface for a SwitchBot Plug Mini.

    Each operation establishes a BLE connection, sends the command,
    waits for a response via notification, and disconnects.

    Args:
        address: BLE MAC address of the Plug Mini device.
        timeout: Connection and response timeout in seconds.

    Example::

        plug = PlugMini("XX:XX:XX:XX:XX:XX")
        is_on = await plug.turn_on()
    """

    def __init__(self, address: str, timeout: float = 10.0) -> None:
        self._address = address
        self._timeout = timeout

    @property
    def address(self) -> str:
        """BLE MAC address of the device."""
        return self._address

    async def _send_command(self, command: bytes) -> bytes:
        """Send a command and wait for a notification response.

        Args:
            command: Command bytes to write to the TX characteristic.

        Returns:
            Response bytes received via RX notification.

        Raises:
            PlugNotFoundError: If the device is not found.
            PlugConnectionError: If connection or communication fails.
            PlugCommandError: If no response is received within timeout.
        """
        response_event = asyncio.Event()
        response_data: list[bytes] = []

        def notification_handler(
            _sender: Any, data: bytearray
        ) -> None:
            response_data.append(bytes(data))
            response_event.set()

        try:
            async with BleakClient(
                self._address, timeout=self._timeout
            ) as client:
                await client.start_notify(RX_UUID, notification_handler)
                await client.write_gatt_char(TX_UUID, command, response=True)

                try:
                    await asyncio.wait_for(
                        response_event.wait(), timeout=self._timeout
                    )
                except asyncio.TimeoutError:
                    msg = (
                        f"No response from device {self._address} "
                        f"within {self._timeout}s"
                    )
                    raise PlugCommandError(msg) from None

                await client.stop_notify(RX_UUID)

        except BleakDeviceNotFoundError as exc:
            msg = f"Device not found: {self._address}"
            raise PlugNotFoundError(msg) from exc
        except PlugCommandError:
            raise
        except BleakError as exc:
            msg = f"Connection failed to {self._address}: {exc}"
            raise PlugConnectionError(msg) from exc

        if not response_data:
            msg = f"No response data from device {self._address}"
            raise PlugCommandError(msg)

        return response_data[0]

    async def turn_on(self) -> bool:
        """Turn the Plug Mini ON.

        Returns:
            True if the device confirms it is ON.

        Raises:
            PlugNotFoundError: If the device is not found.
            PlugConnectionError: If connection fails.
            PlugCommandError: If the command fails.
        """
        command = build_turn_on_command()
        response = await self._send_command(command)
        try:
            return parse_power_response(response)
        except ValueError as exc:
            msg = f"Invalid power response: {response.hex()}"
            raise PlugCommandError(msg) from exc

    async def turn_off(self) -> bool:
        """Turn the Plug Mini OFF.

        Returns:
            True if the device confirms it is ON (should be False for OFF).

        Raises:
            PlugNotFoundError: If the device is not found.
            PlugConnectionError: If connection fails.
            PlugCommandError: If the command fails.
        """
        command = build_turn_off_command()
        response = await self._send_command(command)
        try:
            return parse_power_response(response)
        except ValueError as exc:
            msg = f"Invalid power response: {response.hex()}"
            raise PlugCommandError(msg) from exc

    async def toggle(self) -> None:
        """Toggle the Plug Mini power state.

        Note:
            The toggle command does not return a power state response.

        Raises:
            PlugNotFoundError: If the device is not found.
            PlugConnectionError: If connection fails.
            PlugCommandError: If the command fails.
        """
        command = build_toggle_command()
        await self._send_command(command)

    async def get_status(self) -> bool:
        """Get the current power state of the Plug Mini.

        Returns:
            True if ON, False if OFF.

        Raises:
            PlugNotFoundError: If the device is not found.
            PlugConnectionError: If connection fails.
            PlugCommandError: If the command fails.
        """
        command = build_get_status_command()
        response = await self._send_command(command)
        try:
            return parse_status_response(response)
        except ValueError as exc:
            msg = f"Invalid status response: {response.hex()}"
            raise PlugCommandError(msg) from exc
