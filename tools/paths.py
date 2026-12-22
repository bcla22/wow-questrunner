"""Where things live. Shared by every script in tools/.

The repository holds the addon folder; the game install is somewhere else.
Set WOW_DIR to the game's `_forever_` folder if it isn't at the default WSL path below.
"""
import os
import pathlib

REPO = pathlib.Path(__file__).resolve().parent.parent
ADDON = REPO / "QuestRunner"                # the addon players get
DIST = REPO / "dist"                        # release zips

DEFAULT_WOW_DIR = "/mnt/c/Program Files (x86)/World of Warcraft/_forever_"
WOW = pathlib.Path(os.environ.get("WOW_DIR") or DEFAULT_WOW_DIR)
WOW_ADDONS = WOW / "Interface" / "AddOns"


def toc_files(toc_text):
    """Files a .toc loads, in order, as paths relative to the addon folder."""
    lines = (line.strip() for line in toc_text.splitlines())
    return [line.replace("\\", "/") for line in lines if line and not line.startswith("#")]
