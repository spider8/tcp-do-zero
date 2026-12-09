# Gera as camadas do ícone: um diagrama de sequência, com duas linhas de vida (ana e web) e
# três segmentos cruzando entre elas: o SYN, o ack de volta e os dados.
# Uso: python3 Icon/make-layers.py  (grava em Icon/AppIcon.icon/Assets)
import math
from pathlib import Path

LEFT, RIGHT = 312, 712
TOP, BOTTOM = 262, 776
STROKE = 50


def svg(body):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
        + body
        + "</svg>\n"
    )


def arrow(x1, y1, x2, y2, color):
    """Uma seta grossa de (x1, y1) até a ponta (x2, y2)."""
    angle = math.atan2(y2 - y1, x2 - x1)
    head, spread = 104, math.radians(30)
    # O traço para antes da ponta, para não aparecer por baixo dela.
    sx, sy = x2 - math.cos(angle) * head * 0.7, y2 - math.sin(angle) * head * 0.7
    a = (x2 - head * math.cos(angle - spread), y2 - head * math.sin(angle - spread))
    b = (x2 - head * math.cos(angle + spread), y2 - head * math.sin(angle + spread))
    return (
        f'  <line x1="{x1}" y1="{y1}" x2="{sx:.1f}" y2="{sy:.1f}" stroke="{color}" '
        f'stroke-width="{STROKE}" stroke-linecap="round"/>\n'
        f'  <path d="M{x2} {y2} L{a[0]:.1f} {a[1]:.1f} L{b[0]:.1f} {b[1]:.1f} Z" fill="{color}" '
        f'stroke="{color}" stroke-width="16" stroke-linejoin="round"/>\n'
    )


layers = {
    # As duas pontas: uma cabeça de host e a linha de vida descendo.
    "pontas": "".join(
        f'  <rect x="{x - 92}" y="{TOP - 80}" width="184" height="118" rx="34" fill="#C9D5FF"/>\n'
        f'  <line x1="{x}" y1="{TOP + 70}" x2="{x}" y2="{BOTTOM}" stroke="#8C9CD6" '
        f'stroke-width="30" stroke-linecap="round"/>\n'
        for x in (LEFT, RIGHT)
    ),
    "syn": arrow(LEFT + 4, 380, RIGHT - 30, 468, "#F2B15C"),
    "ack": arrow(RIGHT - 4, 524, LEFT + 30, 612, "#58D3C4"),
    "dados": arrow(LEFT + 4, 668, RIGHT - 30, 756, "#86AEFF"),
}

out = Path(__file__).parent / "AppIcon.icon" / "Assets"
out.mkdir(parents=True, exist_ok=True)
for name, body in layers.items():
    (out / f"{name}.svg").write_text(svg(body))
    print(name, "ok")
