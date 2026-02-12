"""BLE scanner for SwitchBot Plug Mini devices.

Provides functions to discover SwitchBot Plug Mini devices via BLE scanning
using the bleak library.
"""

from __future__ import annotations

from dataclasses import dataclass

from bleak import BleakScanner
from bleak.backends.scanner import AdvertisementData

from switchbot_plug.protocol import COMPANY_ID, DEVICE_TYPE, is_plug_mini


@dataclass
class PlugMiniDevice:
    """Represents a discovered SwitchBot Plug Mini device.

    Attributes:
        address: BLE MAC address of the device.
        name: Device name from advertisement, if available.
        rssi: Received Signal Strength Indicator (dBm).
        is_on: Power state from advertisement data, if available.
    """

    address: str
    name: str | None
    rssi: int
    is_on: bool | None


def _parse_power_state_from_adv(adv_data: AdvertisementData) -> bool | None:
    """Extract power state from Plug Mini advertisement data.

    The power state is at byte offset 9 in the Manufacturer Data
    (after the 2-byte Company ID which bleak strips):
    - ``0x80`` → ON
    - ``0x00`` → OFF

    Args:
        adv_data: BLE advertisement data.

    Returns:
        True if ON, False if OFF, None if not determinable.
    """
    manufacturer_data = getattr(adv_data, "manufacturer_data", None)
    if not manufacturer_data or COMPANY_ID not in manufacturer_data:
        return None

    mfr_bytes = manufacturer_data[COMPANY_ID]
    # Device type at byte 0, power state at byte 9
    # (byte indices relative to after Company ID)
    if len(mfr_bytes) < 10:
        return None
    if mfr_bytes[0] != DEVICE_TYPE:
        return None

    power_byte = mfr_bytes[9]
    if power_byte == 0x80:
        return True
    if power_byte == 0x00:
        return False
    return None


async def scan_plug_mini(timeout: float = 5.0) -> list[PlugMiniDevice]:
    """Scan for SwitchBot Plug Mini devices via BLE.

    Uses BleakScanner to discover BLE devices and filters for
    Plug Mini devices using protocol identification.

    Args:
        timeout: Scan duration in seconds. Defaults to 5.0.

    Returns:
        List of discovered PlugMiniDevice instances, sorted by RSSI
        (strongest first).
    """
    devices: list[PlugMiniDevice] = []

    discovered = await BleakScanner.discover(
        timeout=timeout,
        return_adv=True,
    )

    for device, adv_data in discovered.values():
        if not is_plug_mini(adv_data):
            continue

        power_state = _parse_power_state_from_adv(adv_data)

        devices.append(
            PlugMiniDevice(
                address=device.address,
                name=device.name,
                rssi=adv_data.rssi if hasattr(adv_data, "rssi") else -100,
                is_on=power_state,
            )
        )

    # Sort by signal strength (strongest first)
    devices.sort(key=lambda d: d.rssi, reverse=True)
    return devices
