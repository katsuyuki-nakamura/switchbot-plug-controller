"""Tests for switchbot_plug package initialization."""

import switchbot_plug


def test_version_exists() -> None:
    """__version__ attribute exists."""
    assert hasattr(switchbot_plug, "__version__")


def test_version_value() -> None:
    """__version__ is '0.1.0'."""
    assert switchbot_plug.__version__ == "0.1.0"


def test_version_is_string() -> None:
    """__version__ is a string type."""
    assert isinstance(switchbot_plug.__version__, str)
