"""Record changes in the star count and render a chart without external image services."""

from datetime import datetime, timezone
import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HISTORY = ROOT / "docs" / "stars.json"
CHART = ROOT / "docs" / "images" / "stars.svg"


def chart(history):
    points = [(datetime.strptime(day, "%Y-%m-%d"), total) for day, total in sorted(history.items())]
    first, last = points[0][0], points[-1][0]
    limit = max(1, max(total for _, total in points))
    span = max(1, (last - first).days)

    def height(value):
        return 140 - 68 * value / limit

    def x(date):
        return 50 + 700 * (date - first).days / span

    line = f"M50,{height(points[0][1]):.1f}" + "".join(
        f" H{x(date):.1f} V{height(n):.1f}" for date, n in points[1:]
    )
    total = points[-1][1]
    label = "star" if total == 1 else "stars"
    start_label = first.strftime("%d %b %Y") if (last - first).days > 1 else first.strftime("%d %b")
    end_label = last.strftime("%d %b %Y")
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 185" role="img" aria-labelledby="title">
  <title id="title">ImageHarvester · {total} {label} on {end_label} UTC</title>
  <style>
    svg {{font: 13px -apple-system, BlinkMacSystemFont, sans-serif; fill: #50637a}}
    .bg {{fill: #f6f8fa}} .rule {{stroke: #d0d7de}} .bold {{fill: #1f2937; font-size: 17px; font-weight: 600}}
    @media (prefers-color-scheme: dark) {{
      svg {{fill: #adb9c9}} .bg {{fill: #161b22}} .rule {{stroke: #374151}} .bold {{fill: #f0f6fc}}
    }}
  </style>
  <rect class="bg" width="800" height="185" rx="14"/>
  <text x="24" y="34" class="bold">ImageHarvester</text>
  <text x="774" y="34" text-anchor="end" class="bold">★ {total} {label}</text>
  <path class="rule" d="M50 72H750 M50 106H750 M50 140H750" stroke-dasharray="4 4"/>
  <g text-anchor="end"><text x="40" y="76">{limit}</text><text x="40" y="144">0</text></g>
  <path d="{line}" fill="none" stroke="#3788eb" stroke-width="3" stroke-linejoin="round"/>
  <circle cx="50" cy="{height(points[0][1]):.1f}" r="4" fill="#3788eb"/>
  <circle cx="{x(last):.1f}" cy="{height(total):.1f}" r="5" fill="#3788eb"/>
  <text x="50" y="166">{start_label}</text>
  <text x="750" y="166" text-anchor="end">{end_label}</text>
</svg>
"""


def main():
    history = json.loads(HISTORY.read_text())
    count = int(os.environ["STAR_COUNT"])
    if count < 0:
        raise ValueError("Invalid star count")
    today = datetime.now(timezone.utc).date().isoformat()
    if count != history[max(history)]:
        history[today] = count
        HISTORY.write_text(json.dumps(history, indent=2) + "\n")
    CHART.write_text(chart(history))


if __name__ == "__main__":
    main()
