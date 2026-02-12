"""BLE scanner for SwitchBot Plug Mini devices.

Provides functions to discover SwitchBot Plug Mini devices via BLE scanning
using the bleak library.
"""

from __future__ import annotations

from dataclasses import dataclass

from bleak import BleakScanner
from bleak.backends.scanner import AdvertisementData

from switchbot_plug.protocol import COMPANY_ID, is_plug_mini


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

    The power state is in the Manufacturer Data (Company ID 0x0969).
    Layout (after Company ID, which bleak strips):
      Byte 0-5: MAC address (big-endian)
      Byte 6:   Sequence number
      Byte 7:   Power state bit (bit 7: 0x80=ON, 0x00=OFF)

    Args:
        adv_data: BLE advertisement data.

    Returns:
        True if ON, False if OFF, None if not determinable.
    """
    manufacturer_data = getattr(adv_data, "manufacturer_data", None)
    if not manufacturer_data or COMPANY_ID not in manufacturer_data:
        return None

    mfr_bytes = manufacturer_data[COMPANY_ID]
    if len(mfr_bytes) < 8:
        return None

    power_byte = mfr_bytes[7]
    if power_byte & 0x80:
        return True
    return False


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
