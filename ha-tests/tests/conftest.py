"""Point Home Assistant's custom_components lookup at this repo (the test harness ships its own package)."""
import pathlib

import custom_components

_ROOT = str(pathlib.Path(__file__).resolve().parent.parent.parent / "custom_components")
if _ROOT not in custom_components.__path__:
    custom_components.__path__.append(_ROOT)
