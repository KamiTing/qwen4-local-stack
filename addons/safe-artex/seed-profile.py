"""Idempotently seed ARTEX SQLite with local Qwen4 profiles, isolated browser MCP, and workers=1."""
import json
import os
import sqlite3
import sys

db_path = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/.local/share/qwen4-local-stack/artex-data/artex.sqlite")
basalt_port = os.environ.get("ARTEX_BASALT_PORT", "11441")
model_id = os.environ.get("ARTEX_LLM_MODEL", "qwen4-mtp:128k")
ctx_k = int(os.environ.get("ARTEX_CTX_K", "128"))
egress_mode = os.environ.get("ARTEX_EGRESS_MODE", "off").lower()
egress_port = os.environ.get("ARTEX_EGRESS_PORT", "8899")
browser_host_dir = os.environ.get(
    "ARTEX_BROWSER_DIR",
    os.path.expanduser("~/.local/share/qwen4-local-stack/artex-browser"),
)
base_url = f"http://127.0.0.1:{basalt_port}/v1"

if not os.path.exists(db_path):
    sys.exit(0)

con = sqlite3.connect(db_path, timeout=10)
try:
    # 1. Seed tiered local Qwen4 LLM profiles (Worker=medium, Planner=xhigh) if llm_profiles is empty
    has_tbl = con.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='llm_profiles'"
    ).fetchone()
    if has_tbl:
        cnt = con.execute("SELECT COUNT(*) FROM llm_profiles").fetchone()[0]
        if cnt == 0:
            con.execute(
                """
                INSERT INTO llm_profiles (
                    name, format, base_url, proxy, model, api_key, api_key_hint,
                    rate_per_second, rate_per_minute, context_window_k,
                    reasoning_effort, thinking_type, is_default, priority, pool_exclude,
                    streaming, max_tokens, max_tokens_field, session_header_key
                ) VALUES (?, ?, ?, '', ?, ?, ?, 0, 0, ?, ?, '', ?, ?, ?, 1, ?, '', '')
                """,
                (
                    "Qwen4-Local-128K (Medium)",
                    "openai",
                    base_url,
                    model_id,
                    "local-backend",
                    "loca...kend",
                    ctx_k,
                    "medium",
                    1,
                    100,
                    0,
                    16384,
                ),
            )
            con.execute(
                """
                INSERT INTO llm_profiles (
                    name, format, base_url, proxy, model, api_key, api_key_hint,
                    rate_per_second, rate_per_minute, context_window_k,
                    reasoning_effort, thinking_type, is_default, priority, pool_exclude,
                    streaming, max_tokens, max_tokens_field, session_header_key
                ) VALUES (?, ?, ?, '', ?, ?, ?, 0, 0, ?, ?, '', ?, ?, ?, 1, ?, '', '')
                """,
                (
                    "Qwen4-Local-128K (xhigh)",
                    "openai",
                    base_url,
                    model_id,
                    "local-backend",
                    "loca...kend",
                    ctx_k,
                    "xhigh",
                    0,
                    50,
                    1,
                    32768,
                ),
            )
            has_agents = con.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='agents'"
            ).fetchone()
            if has_agents:
                con.execute("UPDATE agents SET llm_profile_id=2 WHERE key='planner'")
            con.commit()
            print("SEEDED_QWEN4_PROFILES=2 (Planner=xhigh, Worker=medium)")

    # 2. Configure built-in 'browser' MCP to use the isolated read-only Playwright + Chromium
    cli_host = os.path.join(browser_host_dir, "app", "node_modules", "@playwright", "mcp", "cli.js")
    if os.path.exists(cli_host):
        has_mcp = con.execute(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='mcp_servers'"
        ).fetchone()
        if has_mcp:
            args = [
                "/opt/artex-browser/app/node_modules/@playwright/mcp/cli.js",
                "--headless",
                "--isolated",
                "--no-sandbox",
            ]
            env_map = {"PLAYWRIGHT_BROWSERS_PATH": "/opt/artex-browser/browsers"}
            if egress_mode == "ssrf-proxy":
                proxy_url = f"http://127.0.0.1:{egress_port}"
                args.extend(["--proxy-server", proxy_url, "--proxy-bypass", "127.0.0.1,localhost"])
                env_map.update(
                    {
                        "HTTP_PROXY": proxy_url,
                        "HTTPS_PROXY": proxy_url,
                        "NO_PROXY": "127.0.0.1,localhost",
                    }
                )
            args_json = json.dumps(args)
            env_json = json.dumps(env_map)
            row = con.execute("SELECT id, command, args, env FROM mcp_servers WHERE name='browser'").fetchone()
            if row and (row[1] == "npx" or row[2] != args_json or row[3] != env_json):
                con.execute(
                    "UPDATE mcp_servers SET command=?, args=?, env=?, enabled=1 WHERE id=?",
                    ("/opt/node/bin/node", args_json, env_json, row[0]),
                )
                con.commit()
                print(f"UPDATED_BROWSER_MCP=ISOLATED ({egress_mode})")
            elif not row:
                con.execute(
                    "INSERT INTO mcp_servers (name, transport, command, args, env, enabled) VALUES ('browser','stdio',?,?,?,1)",
                    ("/opt/node/bin/node", args_json, env_json),
                )
                con.commit()
                print(f"INSERTED_BROWSER_MCP=ISOLATED ({egress_mode})")

    # 3. Set workers=1 to avoid single-GPU KV cache thrashing on local backends
    has_set = con.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='settings'"
    ).fetchone()
    if has_set:
        con.execute(
            "INSERT INTO settings (key, value) VALUES ('workers', '1') ON CONFLICT(key) DO NOTHING"
        )
        con.commit()
finally:
    con.close()
