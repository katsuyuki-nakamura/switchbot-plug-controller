"""Tests for switchbot_plug CLI entrypoint."""

from click.testing import CliRunner

from switchbot_plug.cli import main


def test_cli_group_exists() -> None:
    """main is a click Group."""
    assert main is not None
    assert hasattr(main, "commands")


def test_cli_help() -> None:
    """--help returns exit code 0 and shows usage."""
    runner = CliRunner()
    result = runner.invoke(main, ["--help"])
    assert result.exit_code == 0
    assert "SwitchBot Plug Mini BLE controller" in result.output


def test_cli_no_args() -> None:
    """Invoking with no args shows help and exits 0."""
    runner = CliRunner()
    result = runner.invoke(main, [])
    assert result.exit_code == 0


def test_cli_unknown_command() -> None:
    """Invoking with unknown command returns non-zero exit code."""
    runner = CliRunner()
    result = runner.invoke(main, ["nonexistent"])
    assert result.exit_code != 0
    assert "Error" in result.output or "No such command" in result.output
