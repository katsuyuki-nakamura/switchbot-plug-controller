"""CLI entry point for SwitchBot Plug Mini BLE controller.

Provides scan, on, off, toggle, and status subcommands.
"""

from __future__ import annotations

import asyncio
import re
import sys

import click

from switchbot_plug.plug import (
    PlugCommandError,
    PlugConnectionError,
    PlugMini,
    PlugNotFoundError,
)
from switchbot_plug.scanner import scan_plug_mini

# MAC address pattern: XX:XX:XX:XX:XX:XX
_MAC_PATTERN = re.compile(
    r"^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$"
)


def _validate_mac(
    ctx: click.Context, param: click.Parameter, value: str
) -> str:
    """Validate MAC address format."""
    if not _MAC_PATTERN.match(value):
        raise click.BadParameter(
            f"無効なMACアドレス形式: {value} "
            "(XX:XX:XX:XX:XX:XX 形式で指定してください)"
        )
    return value


def _handle_ble_error(exc: Exception) -> None:
    """Print a user-friendly error message and exit."""
    if isinstance(exc, PlugNotFoundError):
        click.echo(f"✗ エラー: デバイスが見つかりません — {exc}", err=True)
    elif isinstance(exc, PlugConnectionError):
        click.echo(f"✗ エラー: 接続に失敗しました — {exc}", err=True)
    elif isinstance(exc, PlugCommandError):
        click.echo(f"✗ エラー: コマンドが失敗しました — {exc}", err=True)
    else:
        click.echo(f"✗ エラー: {exc}", err=True)
    sys.exit(1)


@click.group(invoke_without_command=True)
@click.pass_context
def main(ctx: click.Context) -> None:
    """SwitchBot Plug Mini BLE controller."""
    if ctx.invoked_subcommand is None:
        click.echo(ctx.get_help())


@main.command()
@click.option(
    "--timeout",
    default=5.0,
    type=float,
    help="スキャンタイムアウト（秒）",
)
def scan(timeout: float) -> None:
    """周囲の Plug Mini を検出"""
    try:
        devices = asyncio.run(scan_plug_mini(timeout=timeout))
    except Exception as exc:
        _handle_ble_error(exc)
        return  # pragma: no cover

    if not devices:
        click.echo("Plug Mini が見つかりませんでした")
        return

    # Table header
    click.echo(f"{'アドレス':<20} {'名前':<20} {'RSSI':>5} {'状態':<5}")
    click.echo("-" * 55)

    for dev in devices:
        state = "—"
        if dev.is_on is True:
            state = "ON"
        elif dev.is_on is False:
            state = "OFF"

        name = dev.name or "(不明)"
        click.echo(f"{dev.address:<20} {name:<20} {dev.rssi:>5} {state:<5}")


@main.command(name="on")
@click.option(
    "--addr",
    required=True,
    callback=_validate_mac,
    help="Plug Mini の MAC アドレス",
)
def turn_on(addr: str) -> None:
    """電源ON"""
    plug = PlugMini(addr)
    try:
        asyncio.run(plug.turn_on())
        click.echo(f"✓ 電源をONにしました ({addr})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


@main.command(name="off")
@click.option(
    "--addr",
    required=True,
    callback=_validate_mac,
    help="Plug Mini の MAC アドレス",
)
def turn_off(addr: str) -> None:
    """電源OFF"""
    plug = PlugMini(addr)
    try:
        asyncio.run(plug.turn_off())
        click.echo(f"✓ 電源をOFFにしました ({addr})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


@main.command()
@click.option(
    "--addr",
    required=True,
    callback=_validate_mac,
    help="Plug Mini の MAC アドレス",
)
def toggle(addr: str) -> None:
    """電源トグル"""
    plug = PlugMini(addr)
    try:
        asyncio.run(plug.toggle())
        click.echo(f"✓ 電源をトグルしました ({addr})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


@main.command()
@click.option(
    "--addr",
    required=True,
    callback=_validate_mac,
    help="Plug Mini の MAC アドレス",
)
def status(addr: str) -> None:
    """電源状態を取得"""
    plug = PlugMini(addr)
    try:
        is_on = asyncio.run(plug.get_status())
        state = "ON" if is_on else "OFF"
        click.echo(f"電源状態: {state} ({addr})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


if __name__ == "__main__":
    main()
