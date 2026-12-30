#!/usr/bin/env python3
"""Query MCP discovery only. Never sends a DAW operation."""
import json
from pathlib import Path
import subprocess
import sys

def discover(command):
    requests = [
        ("initialize", dict(protocolVersion="2025-06-18", capabilities={}, clientInfo=dict(name="duo-check",version="1.0.0"))),
        ("notifications/initialized", {}),
        ("tools/list", {}), ("resources/list", {}), ("resources/templates/list", {}), ("prompts/list", {})
    ]
    result = {}
    p = subprocess.Popen([str(Path(command).resolve())], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    try:
        for i, (method, params) in enumerate(requests, 1):
            req = dict(jsonrpc="2.0", method=method, params=params)
            if i != 2:
                req["id"] = i
            p.stdin.write(json.dumps(req)+"\n")
            p.stdin.flush()
            if i == 2:
                continue
            while True:
                line = p.stdout.readline()
                if not line:
                    raise RuntimeError("Server closed before reply to "+method)
                reply = json.loads(line)
                if reply.get("id") == i:
                    if "error" in reply:
                        raise RuntimeError(str(reply["error"]))
                    result[method] = reply["result"]
                    break
        p.stdin.close()
        p.wait(timeout=8)
    finally:
        if p.poll() is None:
            p.kill()
            p.wait()
    if not result["tools/list"]["tools"]:
        raise RuntimeError("No tools listed")
    return result

if __name__ == "__main__":
    import signal
    signal.alarm(35)
    data = discover(sys.argv[1])
    print(data["initialize"]["serverInfo"], len(data["tools/list"]["tools"]), "tools")
    if len(sys.argv)>2:
        Path(sys.argv[2]).write_text(json.dumps(data,ensure_ascii=False,sort_keys=True,indent=1)+"\n")
