"""Device configuration storage.

Manages registered SwitchBot Plug Mini devices in a JSON config file
at ~/.config/switchbot-plug/devices.json.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

_CONFIG_DIR = Path.home() / ".config" / "switchbot-plug"
_DEVICES_FILE = _CONFIG_DIR / "devices.json"


def _load_devices() -> dict[str, str]:
    """Load registered devices from config file.

    Returns:
        dict mapping device name to MAC address.
    """
    if not _DEVICES_FILE.exists():
        return {}
    try:
        data: Any = json.loads(_DEVICES_FILE.read_text(encoding="utf-8"))
        if isinstance(data, dict):
            return {str(k): str(v) for k, v in data.items()}
    except (json.JSONDecodeError, OSError):
        pass
    return {}


def _save_devices(devices: dict[str, str]) -> None:
    """Save devices to config file."""
    _CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    _DEVICES_FILE.write_text(
        json.dumps(devices, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def add_device(name: str, address: str) -> None:
    """Register a device with the given name and MAC address.

    Args:
        name: Human-readable device name.
        address: BLE MAC address (XX:XX:XX:XX:XX:XX).
    """
    devices = _load_devices()
    devices[name] = address
    _save_devices(devices)


def remove_device(name: str) -> bool:
    """Remove a registered device by name.

    Returns:
        True if the device was found and removed, False otherwise.
    """
    devices = _load_devices()
    if name not in devices:
        return False
    del devices[name]
    _save_devices(devices)
    return True


def get_device(name: str) -> str | None:
    """Look up a MAC address by device name.

    Returns:
        MAC address string, or None if not found.
    """
    return _load_devices().get(name)


def list_devices() -> dict[str, str]:
    """Return all registered devices.

    Returns:
        dict mapping device name to MAC address.
    """
    return _load_devices()
