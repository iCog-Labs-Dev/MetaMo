"""Checks that Omega's Python package comes from the configured host root."""
import importlib.util
import os
from pathlib import Path
import sys


def _host_src() -> Path:
    """Example: _host_src() -> Path('/w/repos/Omega/src')"""
    return Path(os.environ["OMEGACLAW_HOST_ROOT"]).resolve() / "src"


def _locations(module) -> list[str]:
    """Example: _locations(src.logger) -> ['/w/repos/Omega/src/logger.py']"""
    file = getattr(module, "__file__", None)
    return [file] if file else list(getattr(module, "__path__", []))


def verify_package() -> str:
    """Before any src.* import: Python would find src in the host root alone.

    Example: verify_package() -> "verified"; a src package elsewhere on the path raises ImportError.
    """
    spec = importlib.util.find_spec("src")
    locations = [Path(location).resolve() for location in (spec.submodule_search_locations or [])] if spec else []
    if locations != [_host_src()]:
        raise ImportError(f"src would not import from {_host_src()} alone: {locations}")
    return "verified"


def verify_origin() -> str:
    """After loading: every src.* module lives under the host root's src.

    Example: verify_origin() -> "verified"; a module from elsewhere raises ImportError.
    """
    root = _host_src()
    modules = [name for name in sys.modules if name == "src" or name.startswith("src.")]
    strays = [name for name in modules
              for location in _locations(sys.modules[name])
              if not Path(location).resolve().is_relative_to(root)]
    if not modules or strays:
        raise ImportError(f"Omega's src package is not from {root}: {strays or 'not loaded'}")
    return "verified"
