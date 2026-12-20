from copy import deepcopy

from . import (
    adapter,
    check,
    cloud,
    cloud_review,
    environment,
    launch,
    resolve,
    review,
    state,
    usage,
    watch,
)
from . import name as naming

ROWS = [
    *adapter.ROWS,
    *check.ROWS,
    *cloud.ROWS,
    *cloud_review.ROWS,
    *environment.ROWS,
    *launch.ROWS,
    *naming.ROWS,
    *resolve.ROWS,
    *review.ROWS,
    *state.ROWS,
    *usage.ROWS,
    *watch.ROWS,
]


def index(rows):
    methods = set()
    result = {}

    for name, fields, expected in rows:
        method = name.replace("-", "_")
        if method in methods:
            raise ValueError(f"duplicate test method: {name}")

        methods.add(method)
        result[name] = fields, expected

    return result


CASES = index(ROWS)


def inputs(name):
    return deepcopy(CASES[name][0])


def recording(name):
    fields, expected = CASES[name]
    # Every input under config/ or work/ must survive unchanged, unless explicitly overridden.
    files = {}

    for path, text in fields.get("files", {}).items():
        if path.startswith(("config/", "work/")):
            text = text.replace("{{bridge}}", "<ROOT>/bridge.sock")

            for field in ("root", "home", "config", "work", "state", "tmp"):
                root = "<ROOT>" if field == "root" else "<ROOT>/" + field
                text = text.replace("{{" + field + "}}", root)

            files[path] = text

    files.update(expected["files"])
    return dict(expected, files={k: v for k, v in files.items() if v is not None})
