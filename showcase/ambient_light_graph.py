#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.9"
# dependencies = []
#
# [tool.uv]
# # macOS /usr/bin/python3 uses Tk 8.5, which draws an empty window.
# python-preference = "only-managed"
# ///
"""Plot the lux readings that ambient_light_subscriber prints.

Usage:
    ./bin/ambient_light_subscriber | ./ambient_light_graph.py

The shebang runs the script with uv. Without uv, use a Python with Tk 8.6 or later.
"""

import collections
import math
import queue
import re
import signal
import sys
import threading
import time
import tkinter as tk
import tkinter.font as tkfont

READING = re.compile(r"AmbientLight:\s+([0-9.+Ee-]+) lux")
MAX_POINTS = 120
DEFAULT_POINTS = 30
MIN_SPAN_SECONDS = 10.0
REFRESH_MS = 250
TIME_STEPS = (
    1,
    2,
    5,
    10,
    15,
    30,
    60,
    120,
    300,
    600,
    900,
    1800,
    3600,
    7200,
    21600,
    86400,
)
MONO_FAMILIES = ("Menlo", "SF Mono", "DejaVu Sans Mono", "Consolas")

PAGE = "#0d0d0d"
SURFACE = "#1a1a19"
INK = "#ffffff"
INK_2 = "#c3c2b7"
MUTED = "#898781"
GRID = "#2c2c2a"
AXIS = "#383835"
SERIES = "#3987e5"
LIVE = "#0ca30c"
PAD = 12


def read_stdin(readings):
    """Queue (receive time, lux) for each reading line, then None at end of input."""
    for line in iter(sys.stdin.readline, ""):
        match = READING.fullmatch(line.strip())
        if match:
            try:
                readings.put((time.time(), float(match.group(1))))
            except ValueError:
                pass
    readings.put(None)


def format_lux(value, decimals=None):
    if decimals is None:
        decimals = 0 if value >= 1000 else 1 if value >= 10 else 2
    return f"{value:,.{decimals}f}"


def nice_step(span, count):
    """Return 1, 2, or 5 times a power of ten, near span / count."""
    raw = span / count
    power = 10 ** math.floor(math.log10(raw))
    return next(f * power for f in (1, 2, 5, 10) if raw <= f * power)


def value_axis(lo, hi):
    """Return (axis low, axis high, tick step) that contain lo .. hi on clean ticks."""
    nonnegative = lo >= 0
    if hi <= lo:
        pad = max(abs(hi) * 0.05, 1.0)
        lo, hi = lo - pad, hi + pad
    step = nice_step(hi - lo, 5)
    low = math.floor(lo / step) * step
    return max(low, 0.0) if nonnegative else low, math.ceil(hi / step) * step, step


def time_ticks(start, end):
    """Return (tick times, strftime format) on local clock boundaries."""
    step = next((s for s in TIME_STEPS if s >= (end - start) / 5), TIME_STEPS[-1])
    fmt = "%H:%M:%S" if step < 60 else "%H:%M" if step < 86400 else "%b %d"
    offset = time.localtime(start).tm_gmtoff
    tick = math.ceil((start + offset) / step) * step - offset
    ticks = []
    while tick <= end:
        ticks.append(tick)
        tick += step
    return ticks, fmt


class Graph:
    def __init__(self, root, readings):
        self.root = root
        self.readings = readings
        self.points = collections.deque(maxlen=MAX_POINTS)
        self.closed_at = None
        self.pointer = None

        families = set(tkfont.families(root))
        family = next(
            (f for f in MONO_FAMILIES if f in families),
            tkfont.nametofont("TkFixedFont").actual("family"),
        )
        self.font = tkfont.Font(root, family=family, size=12)
        self.hero = tkfont.Font(root, family=family, size=30, weight="bold")

        root.title("Ambient light")
        root.configure(bg=PAGE)
        root.geometry("840x520")
        root.minsize(480, 320)

        frame = tk.Frame(root, bg=PAGE, padx=16, pady=16)
        frame.pack(fill="both", expand=True)

        header = tk.Frame(frame, bg=PAGE)
        header.pack(fill="x")
        header.columnconfigure(0, weight=1)
        self.label(header, "Ambient light", INK_2).grid(row=0, column=0, sticky="w")
        status = tk.Frame(header, bg=PAGE)
        status.grid(row=0, column=1, sticky="e")
        self.status_dot = self.label(status, "", MUTED)
        self.status_dot.pack(side="left")
        self.status_text = self.label(status, "", INK_2)
        self.status_text.pack(side="left")

        value = tk.Frame(header, bg=PAGE)
        value.grid(row=1, column=0, sticky="w")
        self.value = self.label(value, "", INK, self.hero)
        self.value.pack(side="left")
        self.label(value, "lux", INK_2).pack(
            side="left", anchor="s", padx=(8, 0), pady=(0, 7)
        )
        self.stats = self.label(header, "", INK_2)
        self.stats.grid(row=1, column=1, sticky="se", pady=(0, 7))

        self.canvas = tk.Canvas(frame, bg=SURFACE, highlightthickness=0)
        self.canvas.pack(fill="both", expand=True, pady=12)
        self.canvas.bind("<Configure>", lambda _: self.redraw())
        self.canvas.bind("<Motion>", lambda event: self.point(event.x))
        self.canvas.bind("<Leave>", lambda _: self.point(None))

        footer = tk.Frame(frame, bg=PAGE)
        footer.pack(fill="x")
        self.label(footer, "points", INK_2).pack(side="left")
        self.count = tk.IntVar(value=DEFAULT_POINTS)
        tk.Scale(
            footer,
            variable=self.count,
            from_=2,
            to=MAX_POINTS,
            orient="horizontal",
            showvalue=False,
            command=lambda _: self.refresh(),
            bg=INK_2,
            fg=INK_2,
            troughcolor=AXIS,
            activebackground=INK,
            highlightthickness=0,
            bd=0,
            sliderrelief="flat",
            sliderlength=18,
            width=12,
        ).pack(side="left", fill="x", expand=True, padx=12)
        self.count_label = self.label(footer, "", INK)
        self.count_label.pack(side="left")

        self.poll()

    def label(self, parent, text, color, font=None):
        return tk.Label(parent, text=text, bg=PAGE, fg=color, font=font or self.font)

    def shown(self):
        return list(self.points)[-self.count.get() :]

    def poll(self):
        try:
            while True:
                item = self.readings.get_nowait()
                if item is None:
                    self.closed_at = time.time()
                else:
                    self.points.append(item)
        except queue.Empty:
            pass
        self.refresh()
        self.root.after(REFRESH_MS, self.poll)

    def point(self, x):
        self.pointer = x
        self.redraw()

    def refresh(self):
        shown = self.shown()
        if self.closed_at is not None:
            dot, text = "○ ", "input closed"
        elif shown:
            dot, text = "● ", "live"
        else:
            dot, text = "○ ", "waiting"
        self.status_dot.config(text=dot, fg=LIVE if text == "live" else MUTED)
        self.status_text.config(text=text)
        self.count_label.config(text=f"{self.count.get():>3}")
        if shown:
            values = [v for _, v in shown]
            self.value.config(text=format_lux(values[-1]))
            self.stats.config(
                text=f"min {format_lux(min(values))}  max {format_lux(max(values))}"
                f"  {len(values)} readings"
            )
        else:
            self.value.config(text="--")
            self.stats.config(text="")
        self.redraw()

    def redraw(self):
        c = self.canvas
        c.delete("all")
        width, height = c.winfo_width(), c.winfo_height()
        shown = self.shown()
        if not shown:
            c.create_text(
                width / 2,
                height / 2,
                text="waiting for readings on standard input",
                fill=MUTED,
                font=self.font,
            )
            return

        now = self.closed_at or time.time()
        start = min(shown[0][0], now - MIN_SPAN_SECONDS)
        values = [v for _, v in shown]
        low, high, step = value_axis(min(values), max(values))
        decimals = max(0, -math.floor(math.log10(step)))
        y_ticks = [low + i * step for i in range(round((high - low) / step) + 1)]
        y_labels = [format_lux(v, decimals) for v in y_ticks]

        left = PAD + max(self.font.measure(text) for text in y_labels) + 10
        right = width - PAD - 6
        top = PAD + 6
        bottom = height - PAD - self.font.metrics("linespace") - 8
        if right - left < 40 or bottom - top < 40:
            return

        def to_x(t):
            return left + (t - start) / (now - start) * (right - left)

        def to_y(v):
            return bottom - (v - low) / (high - low) * (bottom - top)

        for v, text in zip(y_ticks, y_labels):
            y = to_y(v)
            c.create_line(left, y, right, y, fill=AXIS if v == low else GRID)
            c.create_text(
                left - 10, y, text=text, anchor="e", fill=MUTED, font=self.font
            )

        ticks, fmt = time_ticks(start, now)
        label_end = left - 4
        for t in ticks:
            x = to_x(t)
            text = time.strftime(fmt, time.localtime(t))
            half = self.font.measure(text) / 2
            if x - half < label_end or x + half > width - 2:
                continue
            label_end = x + half + 12
            c.create_line(x, bottom, x, bottom + 4, fill=AXIS)
            c.create_text(
                x, bottom + 8, text=text, anchor="n", fill=MUTED, font=self.font
            )

        # The sensor publishes only changes, so each reading holds until the next one.
        coords = []
        for t, v in shown:
            x, y = to_x(t), to_y(v)
            if coords:
                coords += [x, coords[-1]]
            coords += [x, y]
        coords += [right, coords[-1]]
        c.create_line(
            *coords, fill=SERIES, width=2, capstyle="round", joinstyle="round"
        )

        spaced = (right - left) / len(shown) >= 12
        for t, v in shown if spaced else shown[-1:]:
            self.dot(to_x(t), to_y(v), 4)

        if self.pointer is not None and left <= self.pointer <= right:
            target = start + (self.pointer - left) / (right - left) * (now - start)
            t, v = min(shown, key=lambda point: abs(point[0] - target))
            x, y = to_x(t), to_y(v)
            c.create_line(x, top, x, bottom, fill=MUTED)
            self.dot(x, y, 5)
            text = (
                f"{time.strftime('%H:%M:%S', time.localtime(t))}  {format_lux(v)} lux"
            )
            box = self.font.measure(text) + 16
            bx = x + 8 if x + 8 + box <= right else x - 8 - box
            c.create_rectangle(
                bx,
                top,
                bx + box,
                top + self.font.metrics("linespace") + 10,
                fill=PAGE,
                outline=AXIS,
            )
            c.create_text(
                bx + 8, top + 5, text=text, anchor="nw", fill=INK, font=self.font
            )

    def dot(self, x, y, r):
        self.canvas.create_oval(
            x - r, y - r, x + r, y + r, fill=SERIES, outline=SURFACE, width=2
        )


def main():
    if sys.stdin.isatty():
        print(
            "usage: ./bin/ambient_light_subscriber | ./ambient_light_graph.py",
            file=sys.stderr,
        )
        return 2
    if sys.platform == "darwin" and tk.TkVersion < 8.6:
        print(
            f"ambient_light_graph: Tk {tk.TkVersion} draws an empty window on macOS;"
            " use a Python with Tk 8.6 or later",
            file=sys.stderr,
        )
        return 1
    readings = queue.Queue()
    threading.Thread(target=read_stdin, args=(readings,), daemon=True).start()
    root = tk.Tk()
    # Tk swallows exceptions in callbacks, so KeyboardInterrupt would not stop mainloop.
    signal.signal(signal.SIGINT, lambda *_: root.destroy())
    Graph(root, readings)
    root.mainloop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
