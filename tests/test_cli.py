"""Tests for switchbot_plug CLI entrypoint."""

from __future__ import annotations

from pathlib import Path
from unittest.mock import AsyncMock, patch

import pytest
from click.testing import CliRunner

from switchbot_plug.cli import main
from switchbot_plug.plug import (
    PlugCommandError,
    PlugConnectionError,
    PlugNotFoundError,
)
from switchbot_plug.scanner import PlugMiniDevice


@pytest.fixture()
def runner() -> CliRunner:
    """Create a Click test runner."""
    return CliRunner()


VALID_ADDR = "AA:BB:CC:DD:EE:FF"


# ─── Group / Help ──────────────────────────────────────────────────


class TestGroup:
    """Test the CLI group and help."""

    def test_cli_group_exists(self, runner: CliRunner) -> None:
        assert main is not None
        assert hasattr(main, "commands")

    def test_cli_help(self, runner: CliRunner) -> None:
        result = runner.invoke(main, ["--help"])
        assert result.exit_code == 0
        assert "SwitchBot Plug Mini" in result.output

    def test_cli_no_args_shows_help(self, runner: CliRunner) -> None:
        result = runner.invoke(main, [])
        assert result.exit_code == 0

    def test_cli_unknown_command(self, runner: CliRunner) -> None:
        result = runner.invoke(main, ["nonexistent"])
        assert result.exit_code != 0

    def test_subcommands_registered(self) -> None:
        """All 6 subcommands should be registered."""
        commands = main.commands  # type: ignore[attr-defined]
        for name in ["scan", "on", "off", "toggle", "status", "device"]:
            assert name in commands, f"'{name}' not registered"


# ─── Scan ──────────────────────────────────────────────────────────


class TestScan:
    """Test the scan subcommand."""

    def test_scan_finds_devices(self, runner: CliRunner) -> None:
        devices = [
            PlugMiniDevice(
                address="AA:BB:CC:DD:EE:FF",
                name="Plug1",
                rssi=-45,
                is_on=True,
            ),
            PlugMiniDevice(
                address="11:22:33:44:55:66",
                name=None,
                rssi=-70,
                is_on=False,
            ),
        ]
        with patch(
            "switchbot_plug.cli.scan_plug_mini",
            new_callable=AsyncMock,
            return_value=devices,
        ):
            result = runner.invoke(main, ["scan"])

        assert result.exit_code == 0
        assert "AA:BB:CC:DD:EE:FF" in result.output
        assert "Plug1" in result.output
        assert "ON" in result.output
        assert "11:22:33:44:55:66" in result.output
        assert "OFF" in result.output

    def test_scan_no_devices(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.scan_plug_mini",
            new_callable=AsyncMock,
            return_value=[],
        ):
            result = runner.invoke(main, ["scan"])

        assert result.exit_code == 0
        assert "見つかりませんでした" in result.output

    def test_scan_with_timeout(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.scan_plug_mini",
            new_callable=AsyncMock,
            return_value=[],
        ) as mock_scan:
            runner.invoke(main, ["scan", "--timeout", "10.0"])

        mock_scan.assert_called_once_with(timeout=10.0)

    def test_scan_unknown_power_state(
        self, runner: CliRunner
    ) -> None:
        devices = [
            PlugMiniDevice(
                address="AA:BB:CC:DD:EE:FF",
                name="Plug",
                rssi=-50,
                is_on=None,
            ),
        ]
        with patch(
            "switchbot_plug.cli.scan_plug_mini",
            new_callable=AsyncMock,
            return_value=devices,
        ):
            result = runner.invoke(main, ["scan"])

        assert result.exit_code == 0
        assert "—" in result.output


# ─── On ───────────────────────────────────────────────────────────


class TestOn:
    """Test the on subcommand."""

    def test_on_success(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.turn_on = AsyncMock(return_value=True)

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "on"]
            )

        assert result.exit_code == 0
        assert "✓" in result.output
        assert "ON" in result.output

    def test_on_missing_addr_and_name(self, runner: CliRunner) -> None:
        result = runner.invoke(main, ["on"])
        assert result.exit_code != 0
        assert "--addr または --name" in result.output

    def test_on_invalid_addr(self, runner: CliRunner) -> None:
        result = runner.invoke(
            main, ["--addr", "invalid", "on"]
        )
        assert result.exit_code != 0
        assert "無効なMACアドレス" in result.output

    def test_on_device_not_found(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.turn_on = AsyncMock(
                side_effect=PlugNotFoundError("not found")
            )

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "on"]
            )

        assert result.exit_code == 1
        assert "見つかりません" in result.output

    def test_on_connection_error(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.turn_on = AsyncMock(
                side_effect=PlugConnectionError("timeout")
            )

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "on"]
            )

        assert result.exit_code == 1
        assert "接続に失敗" in result.output


# ─── Off ──────────────────────────────────────────────────────────


class TestOff:
    """Test the off subcommand."""

    def test_off_success(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.turn_off = AsyncMock(return_value=False)

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "off"]
            )

        assert result.exit_code == 0
        assert "✓" in result.output
        assert "OFF" in result.output

    def test_off_command_error(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.turn_off = AsyncMock(
                side_effect=PlugCommandError("failed")
            )

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "off"]
            )

        assert result.exit_code == 1
        assert "コマンドが失敗" in result.output


# ─── Toggle ───────────────────────────────────────────────────────


class TestToggle:
    """Test the toggle subcommand."""

    def test_toggle_success(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.toggle = AsyncMock()

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "toggle"]
            )

        assert result.exit_code == 0
        assert "✓" in result.output
        assert "トグル" in result.output


# ─── Status ───────────────────────────────────────────────────────


class TestStatus:
    """Test the status subcommand."""

    def test_status_on(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.get_status = AsyncMock(return_value=True)

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "status"]
            )

        assert result.exit_code == 0
        assert "ON" in result.output

    def test_status_off(self, runner: CliRunner) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.get_status = AsyncMock(return_value=False)

            result = runner.invoke(
                main, ["--addr", VALID_ADDR, "status"]
            )

        assert result.exit_code == 0
        assert "OFF" in result.output


# ─── MAC Address Validation ──────────────────────────────────────


class TestMacValidation:
    """Test MAC address format validation."""

    @pytest.mark.parametrize(
        "addr",
        [
            "AA:BB:CC:DD:EE:FF",
            "aa:bb:cc:dd:ee:ff",
            "00:11:22:33:44:55",
        ],
    )
    def test_valid_mac_addresses(
        self, runner: CliRunner, addr: str
    ) -> None:
        with patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            instance = MockPlug.return_value
            instance.turn_on = AsyncMock(return_value=True)

            result = runner.invoke(
                main, ["--addr", addr, "on"]
            )

        assert result.exit_code == 0

    @pytest.mark.parametrize(
        "addr",
        [
            "invalid",
            "AA:BB:CC:DD:EE",
            "AA:BB:CC:DD:EE:GG",
            "AA-BB-CC-DD-EE-FF",
            "AABBCCDDEEFF",
        ],
    )
    def test_invalid_mac_addresses(
        self, runner: CliRunner, addr: str
    ) -> None:
        result = runner.invoke(main, ["--addr", addr, "on"])
        assert result.exit_code != 0
        assert "無効なMACアドレス" in result.output


# ─── Device Registration CLI ──────────────────────────────────────


class TestDeviceCli:
    """Test the device subcommand."""

    def test_device_add_and_list(
        self, runner: CliRunner, tmp_path: Path
    ) -> None:
        with patch(
            "switchbot_plug.config._CONFIG_DIR", tmp_path
        ), patch(
            "switchbot_plug.config._DEVICES_FILE",
            tmp_path / "devices.json",
        ):
            result = runner.invoke(
                main,
                ["device", "add", "リビング", "--addr", VALID_ADDR],
            )
            assert result.exit_code == 0
            assert "✓" in result.output

            result = runner.invoke(main, ["device", "list"])
            assert result.exit_code == 0
            assert "リビング" in result.output
            assert VALID_ADDR in result.output

    def test_device_remove(
        self, runner: CliRunner, tmp_path: Path
    ) -> None:
        with patch(
            "switchbot_plug.config._CONFIG_DIR", tmp_path
        ), patch(
            "switchbot_plug.config._DEVICES_FILE",
            tmp_path / "devices.json",
        ):
            runner.invoke(
                main,
                ["device", "add", "リビング", "--addr", VALID_ADDR],
            )
            result = runner.invoke(
                main, ["device", "remove", "リビング"]
            )
            assert result.exit_code == 0
            assert "削除" in result.output

    def test_device_remove_nonexistent(
        self, runner: CliRunner, tmp_path: Path
    ) -> None:
        with patch(
            "switchbot_plug.config._CONFIG_DIR", tmp_path
        ), patch(
            "switchbot_plug.config._DEVICES_FILE",
            tmp_path / "devices.json",
        ):
            result = runner.invoke(
                main, ["device", "remove", "存在しない"]
            )
            assert result.exit_code == 1

    def test_device_list_empty(
        self, runner: CliRunner, tmp_path: Path
    ) -> None:
        with patch(
            "switchbot_plug.config._CONFIG_DIR", tmp_path
        ), patch(
            "switchbot_plug.config._DEVICES_FILE",
            tmp_path / "devices.json",
        ):
            result = runner.invoke(main, ["device", "list"])
            assert result.exit_code == 0
            assert "ありません" in result.output


# ─── --name option ────────────────────────────────────────────────


class TestNameOption:
    """Test using --name instead of --addr."""

    def test_on_with_name(
        self, runner: CliRunner, tmp_path: Path
    ) -> None:
        with patch(
            "switchbot_plug.config._CONFIG_DIR", tmp_path
        ), patch(
            "switchbot_plug.config._DEVICES_FILE",
            tmp_path / "devices.json",
        ), patch(
            "switchbot_plug.cli.PlugMini"
        ) as MockPlug:
            from switchbot_plug.config import add_device

            add_device("リビング", VALID_ADDR)
            instance = MockPlug.return_value
            instance.turn_on = AsyncMock(return_value=True)

            result = runner.invoke(
                main, ["--name", "リビング", "on"]
            )

        assert result.exit_code == 0
        assert "✓" in result.output
        assert VALID_ADDR in result.output

    def test_name_not_registered(
        self, runner: CliRunner, tmp_path: Path
    ) -> None:
        with patch(
            "switchbot_plug.config._CONFIG_DIR", tmp_path
        ), patch(
            "switchbot_plug.config._DEVICES_FILE",
            tmp_path / "devices.json",
        ):
            result = runner.invoke(
                main, ["--name", "未登録", "on"]
            )

        assert result.exit_code != 0
        assert "登録されていません" in result.output

    def test_addr_and_name_exclusive(
        self, runner: CliRunner, tmp_path: Path
    ) -> None:
        with patch(
            "switchbot_plug.config._CONFIG_DIR", tmp_path
        ), patch(
            "switchbot_plug.config._DEVICES_FILE",
            tmp_path / "devices.json",
        ):
            from switchbot_plug.config import add_device

            add_device("リビング", VALID_ADDR)
            result = runner.invoke(
                main,
                ["--addr", VALID_ADDR, "--name", "リビング", "on"],
            )

        assert result.exit_code != 0
        assert "同時に指定できません" in result.output
