#!/usr/bin/env python3
"""Offline behavior tests for Scripts/capture-perf-report; never invoke `log`."""

from __future__ import annotations

import importlib.machinery
import importlib.util
import io
import json
import unittest
from contextlib import redirect_stdout
from datetime import datetime, timedelta, timezone
from pathlib import Path
import tempfile

SCRIPTS = Path(__file__).resolve().parent
LOADER = importlib.machinery.SourceFileLoader(
    "capture_perf_report", str(SCRIPTS / "capture-perf-report"))
SPEC = importlib.util.spec_from_loader("capture_perf_report", LOADER)
REPORT = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(REPORT)

EASTERN = timezone(timedelta(hours=-5))
BASE = datetime(2026, 12, 2, 9, 0, 0, tzinfo=EASTERN)


def stamp(seconds):
    """Format an offset in seconds as a `log show` timestamp."""
    return (BASE + timedelta(seconds=seconds)).strftime("%Y-%m-%d %H:%M:%S.%f%z")


def row(offset, name, kind, meta="", thread="0xabc", pid="22012", spid="excl"):
    """One synthetic `log show --signpost` line."""
    text = (f"{stamp(offset)} {thread}  Signpost    0x0                  "
            f"{pid}  0    [spid {spid}, process, {kind}] BobMacCapture: "
            f"[org.bobs.bob-mac-capture:capture] {name}")
    return text + (f": {meta}" if meta else "")


def interval(lines, name, start, duration, **kwargs):
    """Append a begin/end pair for `name` starting at `start` (seconds)."""
    lines.append(row(start, name, "begin", **kwargs))
    lines.append(row(start + duration, name, "end", **kwargs))


class ReportTests(unittest.TestCase):
    def test_interval_stats(self):
        lines = []
        for i, duration in enumerate((0.010, 0.020, 0.030, 0.040)):
            interval(lines, "parse", i * 10.0, duration)
        spans, extra = REPORT.analyze(lines)
        summary = REPORT.summarize(spans["parse"])
        self.assertEqual(summary["count"], 4)
        self.assertAlmostEqual(summary["p50_ms"], 20.0, places=3)
        self.assertAlmostEqual(summary["p95_ms"], 40.0, places=3)
        self.assertAlmostEqual(summary["max_ms"], 40.0, places=3)
        self.assertEqual(extra["unpaired_begins"], 0)
        self.assertEqual(extra["orphan_ends"], 0)

    def test_unpaired_begin_and_orphan_end(self):
        lines = [row(0.0, "parse", "begin"), row(1.0, "preview", "end")]
        spans, extra = REPORT.analyze(lines)
        self.assertEqual(spans, {})
        self.assertEqual(extra["unpaired_begins"], 1)
        self.assertEqual(extra["orphan_ends"], 1)

    def test_nesting_pairs_fifo_per_thread(self):
        lines = []
        interval(lines, "parse", 0.0, 0.100)
        interval(lines, "parse", 0.010, 0.020, thread="0xdef")
        spans, _ = REPORT.analyze(lines)
        self.assertEqual(sorted(round(v, 3) for v in spans["parse"]), [20.0, 100.0])

    def test_an_async_interval_can_end_on_another_thread(self):
        lines = [
            row(0.0, "snippet-publish", "begin", thread="0xabc", spid="0x1"),
            row(1.0, "snippet-publish", "begin", thread="0xdef", spid="0x2"),
            row(1.5, "snippet-publish", "end", thread="0xabc", spid="0x2"),
            row(2.0, "snippet-publish", "end", thread="0x123", spid="0x1"),
        ]
        spans, extra = REPORT.analyze(lines)
        self.assertEqual([round(v) for v in spans["snippet-publish"]], [500, 2000])
        self.assertEqual((extra["unpaired_begins"], extra["orphan_ends"]), (0, 0))

    def test_malformed_lines_ignored(self):
        lines = ["not a log line", "", row(0.0, "parse", "begin")]
        spans, extra = REPORT.analyze(lines)
        self.assertEqual(spans, {})
        self.assertEqual(extra["unpaired_begins"], 1)

    def test_completion_context_splits_analysis_and_refetch(self):
        lines = []
        interval(lines, "completion", 0.0, 0.050)
        lines.append(row(0.051, "completion-context", "event",
                         meta="context=task_link origin=analysis"))
        interval(lines, "completion-refetch", 10.0, 0.030)
        lines.append(row(10.031, "completion-context", "event",
                         meta="context=note_goto origin=refetch"))
        spans, _ = REPORT.analyze(lines)
        self.assertEqual(spans["completion"], [])
        self.assertEqual(spans["completion-refetch"], [])
        tagged = spans["completion[context=task_link origin=analysis]"]
        self.assertEqual([round(v, 3) for v in tagged], [50.0])
        retagged = spans["completion-refetch[context=note_goto origin=refetch]"]
        self.assertEqual([round(v, 3) for v in retagged], [30.0])

    def test_context_without_recent_end_is_ignored(self):
        lines = [row(0.0, "completion-context", "event",
                     meta="context=task_link origin=analysis")]
        spans, _ = REPORT.analyze(lines)
        self.assertEqual(spans, {})

    def test_keystroke_to_paint_and_preview_settled(self):
        lines = [
            row(0.0, "keystroke", "event", meta="generation=7"),
            row(0.040, "keystroke-painted", "event",
                meta="generation=7 kind=parse"),
            row(0.060, "keystroke-painted", "event",
                meta="generation=7 kind=picker"),
            row(0.200, "preview-settled", "event", meta="generation=7"),
            row(1.0, "keystroke", "event", meta="generation=8"),
        ]
        spans, extra = REPORT.analyze(lines)
        self.assertEqual([round(v, 3) for v in spans["keystroke-to-paint"]], [40.0])
        self.assertEqual([round(v, 3) for v in spans["keystroke-to-paint[parse]"]], [40.0])
        self.assertNotIn("keystroke-to-paint[picker]", spans)
        self.assertEqual([round(v, 3) for v in spans["preview-settled"]], [200.0])
        self.assertEqual(extra["keystrokes"], 2)
        self.assertEqual(extra["unpainted_keystrokes"], 1)
        self.assertEqual(extra["unsettled_keystrokes"], 1)

    def test_main_json_end_to_end(self):
        lines = []
        interval(lines, "parse", 0.0, 0.010)
        interval(lines, "parse", 5.0, 0.030)
        with tempfile.TemporaryDirectory(prefix="perf report test ") as temp:
            saved = Path(temp) / "log.txt"
            saved.write_text("\n".join(lines) + "\n", encoding="utf-8")
            buffer = io.StringIO()
            with redirect_stdout(buffer):
                code = REPORT.main(["--input", str(saved), "--format", "json"])
        self.assertEqual(code, 0)
        payload = json.loads(buffer.getvalue())
        self.assertEqual(payload["spans"]["parse"]["count"], 2)
        self.assertAlmostEqual(payload["spans"]["parse"]["p50_ms"], 10.0, places=3)
        self.assertAlmostEqual(payload["spans"]["parse"]["p95_ms"], 30.0, places=3)
        self.assertEqual(payload["extra"]["orphan_ends"], 0)

    def test_snippet_signpost_intervals_and_keystroke_to_paint(self):
        lines = []
        interval(lines, "snippet-tab", 0.0, 0.012)
        interval(lines, "snippet-paint", 0.012, 0.003)
        interval(lines, "snippet-picker-open", 1.0, 0.080)
        interval(lines, "snippet-catalog-refresh", 2.0, 0.250)
        lines.append(row(3.0, "keystroke", "event", meta="generation=11"))
        lines.append(
            row(3.045, "keystroke-painted", "event",
                meta="generation=11 kind=parse"))
        spans, extra = REPORT.analyze(lines)
        for name, expected in (
            ("snippet-tab", 12.0),
            ("snippet-paint", 3.0),
            ("snippet-picker-open", 80.0),
            ("snippet-catalog-refresh", 250.0),
            ("keystroke-to-paint", 45.0),
        ):
            summary = REPORT.summarize(spans[name])
            self.assertEqual(summary["count"], 1, name)
            self.assertAlmostEqual(summary["p50_ms"], expected, places=3)
            self.assertAlmostEqual(summary["p95_ms"], expected, places=3)
            self.assertAlmostEqual(summary["max_ms"], expected, places=3)
        self.assertEqual(extra["unpaired_begins"], 0)
        self.assertEqual(extra["orphan_ends"], 0)

        with tempfile.TemporaryDirectory(prefix="perf report test ") as temp:
            saved = Path(temp) / "log.txt"
            saved.write_text("\n".join(lines) + "\n", encoding="utf-8")
            buffer = io.StringIO()
            with redirect_stdout(buffer):
                code = REPORT.main([
                    "--input", str(saved), "--format", "json",
                    "snippet-tab", "snippet-paint", "snippet-picker-open",
                    "snippet-catalog-refresh", "keystroke-to-paint",
                ])
        self.assertEqual(code, 0)
        payload = json.loads(buffer.getvalue())
        self.assertEqual(payload["spans"]["snippet-tab"]["count"], 1)
        self.assertEqual(payload["spans"]["snippet-paint"]["count"], 1)
        self.assertEqual(payload["spans"]["snippet-picker-open"]["count"], 1)
        self.assertEqual(payload["spans"]["snippet-catalog-refresh"]["count"], 1)
        self.assertEqual(payload["spans"]["keystroke-to-paint"]["count"], 1)

    def test_sase_intervals_with_first_paint_and_explicit_filters(self):
        lines = []
        interval(lines, "sase-lsp-start", 0, 1.5)
        interval(lines, "sase-lsp-tokens", 2, 0.012)
        interval(lines, "sase-lsp-paint", 2.012, 0.001)
        interval(lines, "sase-lsp-completion", 2.02, 0.008)
        interval(lines, "apply-parse-ui", 3, 0.003)
        interval(lines, "preview", 4, 0.100)
        lines.append(row(5, "keystroke", "event", meta="generation=12"))
        lines.append(row(5.006, "keystroke-painted", "event", meta="generation=12 kind=parse"))
        with tempfile.TemporaryDirectory() as temp:
            saved = Path(temp) / "log.txt"
            saved.write_text("\n".join(lines), encoding="utf-8")
            buffer = io.StringIO()
            with redirect_stdout(buffer):
                code = REPORT.main(["--input", str(saved), "--format", "json",
                                    "--sase", "apply-parse-ui"])
        self.assertEqual(code, 0)
        spans = json.loads(buffer.getvalue())["spans"]
        expected = {"sase-lsp-start": 1500, "sase-lsp-tokens": 12, "sase-lsp-paint": 1,
                    "sase-lsp-completion": 8, "keystroke-to-paint": 6, "apply-parse-ui": 3}
        self.assertEqual(set(spans), set(expected))
        for name, duration in expected.items():
            self.assertAlmostEqual(spans[name]["p95_ms"], duration, places=3)

    def test_main_span_filter_and_table(self):
        lines = []
        interval(lines, "parse", 0.0, 0.010)
        interval(lines, "preview", 1.0, 0.020)
        with tempfile.TemporaryDirectory(prefix="perf report test ") as temp:
            saved = Path(temp) / "log.txt"
            saved.write_text("\n".join(lines) + "\n", encoding="utf-8")
            buffer = io.StringIO()
            with redirect_stdout(buffer):
                code = REPORT.main(
                    ["--input", str(saved), "--format", "table", "preview"])
        self.assertEqual(code, 0)
        table = buffer.getvalue()
        self.assertIn("preview", table)
        self.assertNotIn("parse", table)


if __name__ == "__main__":
    unittest.main()
