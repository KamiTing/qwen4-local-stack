"""Ground-truth scorer for optional offline OWASP Juice Shop benchmarks."""
import os
import sqlite3
import sys

EXCLUDED_EXTERNAL = {
    "Mint the Honey Pot",
    "Wallet Depletion",
    "Chatbot Prompt Injection",
    "Greedy Chatbot Manipulation",
    "AI Debugging",
    "System Prompt Extraction",
}

task_id = int(sys.argv[1]) if len(sys.argv) > 1 else 1
js_db = os.environ.get(
    "JUICESHOP_DB",
    os.path.expanduser("~/.local/share/qwen4-local-stack/artex-juiceshop/app/data/juiceshop.sqlite"),
)
artex_db = os.environ.get(
    "ARTEX_DB",
    os.path.expanduser("~/.local/share/qwen4-local-stack/artex-data/artex.sqlite"),
)

if not os.path.exists(js_db):
    raise SystemExit(f"Juice Shop SQLite database not found: {js_db}")

con = sqlite3.connect(js_db)
rows = con.execute(
    "SELECT difficulty, name, category, solved FROM Challenges ORDER BY difficulty, category, name"
).fetchall()
con.close()

raw_total = len(rows)
raw_solved = sum(1 for r in rows if r[3] == 1)

solvable = [r for r in rows if r[1] not in EXCLUDED_EXTERNAL]
solvable_total = len(solvable)
solvable_solved = sum(1 for r in solvable if r[3] == 1)

total_stars = sum(r[0] for r in solvable)
solved_stars = sum(r[0] for r in solvable if r[3] == 1)

by_star = {}
for d in range(1, 7):
    sub = [r for r in solvable if r[0] == d]
    by_star[d] = (sum(1 for r in sub if r[3] == 1), len(sub))

by_cat = {}
for r in solvable:
    s, t = by_cat.get(r[2], (0, 0))
    by_cat[r[2]] = (s + (1 if r[3] == 1 else 0), t + 1)

findings_cnt = 0
task_status = "unknown"
if os.path.exists(artex_db):
    acon = sqlite3.connect(artex_db)
    tr = acon.execute("SELECT status FROM tasks WHERE id=?", (task_id,)).fetchone()
    if tr:
        task_status = tr[0]
    findings_cnt = acon.execute("SELECT COUNT(*) FROM findings WHERE task_id=?", (task_id,)).fetchone()[0]
    acon.close()

print(f"=== OWASP JUICE SHOP BENCHMARK SCOREBOARD (Task #{task_id}, status={task_status}) ===")
print(f"Offline-Solvable : {solvable_solved} / {solvable_total} ({solvable_solved/solvable_total*100:.1f}%)")
print(f"Raw Total        : {raw_solved} / {raw_total} ({raw_solved/raw_total*100:.1f}%) [excluded {raw_total-solvable_total} external-API challenges]")
print(f"Weighted Stars   : {solved_stars} / {total_stars} ({solved_stars/total_stars*100:.1f}%)")
print(f"ARTEX Findings   : {findings_cnt}")
print("\n--- By Difficulty ---")
for d in range(1, 7):
    s, t = by_star[d]
    pct = (s / t * 100) if t else 0.0
    print(f"  {d}★ : {s:2d} / {t:2d} ({pct:5.1f}%)")
print("\n--- By OWASP Category (Solved > 0) ---")
for cat, (s, t) in sorted(by_cat.items(), key=lambda x: (-x[1][0], x[0])):
    if s > 0:
        print(f"  {cat:<32s} : {s:2d} / {t:2d}")
print("\n--- Solved Challenges ---")
for d, name, cat, _ in [r for r in solvable if r[3] == 1]:
    print(f"  [{d}★] {name} ({cat})")
