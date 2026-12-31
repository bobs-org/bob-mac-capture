#!/usr/bin/env python3
"""Generate the capacity color fixture from the installed SASE's own drawing code.

Run `python3 Scripts/generate-capacity-color-fixture.py`. It continues in the Python
that the `sase` on PATH runs in, asks SASE's TUI for the style of each load, and
writes the colors that style puts on a usage badge.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import sys


REPO_ROOT = Path(__file__).resolve().parents[1]
FIXTURE = REPO_ROOT / "Tests/Fixtures/capacity/sase-colors.json"
IN_SASE_PYTHON = "CAPACITY_COLOR_FIXTURE_IN_SASE"


def enter_sase_python() -> None:
    """Start over in the interpreter named by the first line of the `sase` script."""
    if os.environ.get(IN_SASE_PYTHON):
        return
    sase = shutil.which("sase")
    if sase is None:
        raise SystemExit("Install sase first: its code prints the colors.")
    with open(sase, "rb") as script:
        first = script.readline().decode(errors="replace").strip()
    python = first.removeprefix("#!")
    if python == first or not Path(python).is_file():
        raise SystemExit(f"Cannot tell which Python runs {sase}.")
    environment = {**os.environ, IN_SASE_PYTHON: "1"}
    os.execve(python, [python, "-B", os.path.abspath(__file__)], environment)


def loads() -> list[tuple[str, float | None, float]]:
    """Return every `(tone, used, limit)` in the fixture."""
    cases: list[tuple[str, float | None, float]] = []
    for limit in (4, 5, 8, 10, 20, 32):
        # From idle to one and a half units over the limit.
        cases += [("room", quarter / 4, limit) for quarter in range(limit * 4 + 7)]
    cases += [
        ("room", -1, 8),
        ("room", 31.9, 32),
        ("room", 31.99, 32),
        ("room", 31.994, 32),
        ("room", 31.996, 32),
        ("room", 11.995, 12),
        ("room", 0, 0),
        ("blocked", 3, 8),
        ("unknown", None, 8),
    ]
    return cases


def colors(tone: str, used: float | None, limit: float, *, dark: bool) -> list[str]:
    """Return SASE's `[text, background]` for the load value on a usage badge."""
    from rich.style import Style

    from sase.ace.tui.widgets._usage_indicator_palette import usage_badge_base_style
    from sase.ace.tui.widgets.agent_load_indicator import _build_agent_load_text

    text = _build_agent_load_text(
        limit,
        used,
        dark=dark,
        density="compact",
        source="authoritative",
        accounting_valid=tone != "blocked",
    )
    base = Style.parse(usage_badge_base_style(dark=dark))
    value = text.plain.index("/")
    # The dim words around the value are other spans.
    own = [span.style for span in text.spans if span.start <= value < span.end]
    if len(own) != 1:
        raise SystemExit(f"SASE no longer draws the load as one run: {text!r}")
    style = Style.parse(str(own[0]))
    pair = (style.color or base.color, style.bgcolor or base.bgcolor)
    return [color.get_truecolor().hex.upper() for color in pair]


def main() -> None:
    enter_sase_python()
    lines = [
        json.dumps(
            {
                "tone": tone,
                "used": used,
                "limit": limit,
                "dark": colors(tone, used, limit, dark=True),
                "light": colors(tone, used, limit, dark=False),
            }
        )
        for tone, used, limit in loads()
    ]
    FIXTURE.write_text("[\n" + ",\n".join(lines) + "\n]\n")
    print(f"Wrote {len(lines)} loads to {FIXTURE.relative_to(REPO_ROOT)}")


if __name__ == "__main__":
    sys.exit(main())
