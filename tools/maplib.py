"""Per-map configuration for the generators (tools/maps/<id>.py).

Every generator takes --map <id> (default route1) and reads that map's module through `load()`:

    import maplib
    M = maplib.load()          # the module tools/maps/<id>.py, chosen by --map on the command line

Generators that import each other see the same map, because the choice comes from sys.argv.
"""
import importlib
import os
import sys

DEFAULT_MAP = "route1"
_cache = {}


def map_id(argv=None):
    """The --map value (or --map=<id>) on the command line, else DEFAULT_MAP."""
    args = sys.argv[1:] if argv is None else argv
    for i, a in enumerate(args):
        if a == "--map" and i + 1 < len(args):
            return args[i + 1]
        if a.startswith("--map="):
            return a.split("=", 1)[1]
    return DEFAULT_MAP


def load(mid=None):
    mid = mid or map_id()
    if mid not in _cache:
        tools = os.path.dirname(os.path.abspath(__file__))
        if tools not in sys.path:
            sys.path.insert(0, tools)
        _cache[mid] = importlib.import_module("maps.%s" % mid)
    return _cache[mid]


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)
