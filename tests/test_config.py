"""Tests for switchbot_plug.config device registration."""

from __future__ import annotations

import json
from pathlib import Path
from unittest.mock import patch

import pytest

from switchbot_plug.config import (
    add_device,
    get_device,
    list_devices,
    remove_device,
)

VALID_ADDR = "AA:BB:CC:DD:EE:FF"
VALID_ADDR_2 = "11:22:33:44:55:66"


@pytest.fixture()
def config_dir(tmp_path: Path) -> Path:
    """Use a temporary config directory."""
    config = tmp_path / ".config" / "switchbot-plug"
    with (
        patch("switchbot_plug.config._CONFIG_DIR", config),
        patch(
            "switchbot_plug.config._DEVICES_FILE",
            config / "devices.json",
        ),
    ):
        yield config


class TestAddDevice:
    """Test device registration."""

    def test_add_first_device(self, config_dir: Path) -> None:
        add_device("リビング", VALID_ADDR)
        devices = list_devices()
        assert devices == {"リビング": VALID_ADDR}

    def test_add_multiple_devices(self, config_dir: Path) -> None:
        add_device("リビング", VALID_ADDR)
        add_device("寝室", VALID_ADDR_2)
        devices = list_devices()
        assert len(devices) == 2
        assert devices["リビング"] == VALID_ADDR
        assert devices["寝室"] == VALID_ADDR_2

    def test_overwrite_existing_device(
        self, config_dir: Path
    ) -> None:
        add_device("リビング", VALID_ADDR)
        add_device("リビング", VALID_ADDR_2)
        devices = list_devices()
        assert devices["リビング"] == VALID_ADDR_2


class TestRemoveDevice:
    """Test device removal."""

    def test_remove_existing_device(
        self, config_dir: Path
    ) -> None:
        add_device("リビング", VALID_ADDR)
        assert remove_device("リビング") is True
        assert list_devices() == {}

    def test_remove_nonexistent_device(
        self, config_dir: Path
    ) -> None:
        assert remove_device("存在しない") is False


class TestGetDevice:
    """Test device lookup."""

    def test_get_existing_device(self, config_dir: Path) -> None:
        add_device("リビング", VALID_ADDR)
        assert get_device("リビング") == VALID_ADDR

    def test_get_nonexistent_device(
        self, config_dir: Path
    ) -> None:
        assert get_device("存在しない") is None


class TestListDevices:
    """Test listing registered devices."""

    def test_list_empty(self, config_dir: Path) -> None:
        assert list_devices() == {}

    def test_list_devices(self, config_dir: Path) -> None:
        add_device("リビング", VALID_ADDR)
        add_device("寝室", VALID_ADDR_2)
        devices = list_devices()
        assert len(devices) == 2

    def test_corrupted_config_returns_empty(
        self, config_dir: Path
    ) -> None:
        config_dir.mkdir(parents=True, exist_ok=True)
        (config_dir / "devices.json").write_text(
            "not json", encoding="utf-8"
        )
        assert list_devices() == {}

    def test_config_file_not_dict_returns_empty(
        self, config_dir: Path
    ) -> None:
        config_dir.mkdir(parents=True, exist_ok=True)
        (config_dir / "devices.json").write_text(
            '["a","b"]', encoding="utf-8"
        )
        assert list_devices() == {}
