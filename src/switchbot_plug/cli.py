"""CLI entry point for SwitchBot Plug Mini BLE controller.

Provides scan, on, off, toggle, and status subcommands.
"""

from __future__ import annotations

import asyncio
import re
import sys

import click

from switchbot_plug.config import (
    add_device,
    get_device,
    list_devices,
    remove_device,
)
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
    ctx: click.Context, param: click.Parameter, value: str | None
) -> str | None:
    """Validate MAC address format."""
    if value is None:
        return None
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


def _resolve_address(addr: str | None, name: str | None) -> str:
    """Resolve MAC address from --addr or --name option."""
    if addr and name:
        raise click.UsageError(
            "--addr と --name は同時に指定できません"
        )
    if name:
        resolved = get_device(name)
        if resolved is None:
            raise click.UsageError(
                f"デバイス '{name}' は登録されていません。"
                "\n  switchbot-plug device list で登録済みデバイスを確認してください"
            )
        return resolved
    if addr:
        return addr
    raise click.UsageError(
        "--addr または --name のいずれかを指定してください"
    )


_EPILOG = """
\b
使用例:
  switchbot-plug scan                          周囲の Plug Mini を検出
  switchbot-plug --addr AA:BB:CC:DD:EE:FF on    電源ON
  switchbot-plug --addr AA:BB:CC:DD:EE:FF off   電源OFF
  switchbot-plug --addr AA:BB:CC:DD:EE:FF toggle 電源トグル
  switchbot-plug --addr AA:BB:CC:DD:EE:FF status 状態取得

\b
デバイス登録:
  switchbot-plug device add リビング --addr AA:BB:CC:DD:EE:FF
  switchbot-plug device list
  switchbot-plug --name リビング on              登録名で操作
  switchbot-plug --name リビング status          状態確認
  switchbot-plug device remove リビング
"""


@click.group(invoke_without_command=True, epilog=_EPILOG)
@click.option(
    "--addr",
    default=None,
    callback=_validate_mac,
    expose_value=True,
    is_eager=True,
    help="Plug Mini の MAC アドレス",
)
@click.option("--name", default=None, help="登録済みデバイス名")
@click.pass_context
def main(ctx: click.Context, addr: str | None, name: str | None) -> None:
    """SwitchBot Plug Mini BLE controller."""
    ctx.ensure_object(dict)
    ctx.obj["addr"] = addr
    ctx.obj["name"] = name
    if ctx.invoked_subcommand is None:
        click.echo(ctx.get_help())


def _get_resolved_address(ctx: click.Context) -> str:
    """Resolve address from context (group-level --addr / --name)."""
    return _resolve_address(ctx.obj["addr"], ctx.obj["name"])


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


@main.group()
def device() -> None:
    """デバイスの登録/管理"""


@device.command(name="add")
@click.argument("name")
@click.option(
    "--addr",
    required=True,
    callback=_validate_mac,
    help="Plug Mini の MAC アドレス",
)
def device_add(name: str, addr: str) -> None:
    """デバイスを登録"""
    add_device(name, addr)
    click.echo(f"✓ デバイス '{name}' を登録しました ({addr})")


@device.command(name="remove")
@click.argument("name")
def device_remove(name: str) -> None:
    """登録済みデバイスを削除"""
    if remove_device(name):
        click.echo(f"✓ デバイス '{name}' を削除しました")
    else:
        click.echo(f"✗ デバイス '{name}' は登録されていません", err=True)
        sys.exit(1)


@device.command(name="list")
def device_list() -> None:
    """登録済みデバイス一覧"""
    devices = list_devices()
    if not devices:
        click.echo("登録済みデバイスはありません")
        return
    header_name = "名前"
    header_addr = "アドレス"
    click.echo(f"{header_name:<20} {header_addr:<20}")
    click.echo("-" * 40)
    for dev_name, addr in devices.items():
        click.echo(f"{dev_name:<20} {addr:<20}")


@main.command(name="on")
@click.pass_context
def turn_on(ctx: click.Context) -> None:
    """電源ON"""
    resolved = _get_resolved_address(ctx)
    plug = PlugMini(resolved)
    try:
        asyncio.run(plug.turn_on())
        click.echo(f"✓ 電源をONにしました ({resolved})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


@main.command(name="off")
@click.pass_context
def turn_off(ctx: click.Context) -> None:
    """電源OFF"""
    resolved = _get_resolved_address(ctx)
    plug = PlugMini(resolved)
    try:
        asyncio.run(plug.turn_off())
        click.echo(f"✓ 電源をOFFにしました ({resolved})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


@main.command()
@click.pass_context
def toggle(ctx: click.Context) -> None:
    """電源トグル"""
    resolved = _get_resolved_address(ctx)
    plug = PlugMini(resolved)
    try:
        asyncio.run(plug.toggle())
        click.echo(f"✓ 電源をトグルしました ({resolved})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


@main.command()
@click.pass_context
def status(ctx: click.Context) -> None:
    """電源状態を取得"""
    resolved = _get_resolved_address(ctx)
    plug = PlugMini(resolved)
    try:
        is_on = asyncio.run(plug.get_status())
        state = "ON" if is_on else "OFF"
        click.echo(f"電源状態: {state} ({resolved})")
    except (PlugNotFoundError, PlugConnectionError, PlugCommandError) as exc:
        _handle_ble_error(exc)


if __name__ == "__main__":
    main()
