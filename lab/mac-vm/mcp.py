#!/usr/bin/env python3
"""A call to Verso's MCP server on the macOS test VM (lab/mac-vm/vm.sh mcp; SPEC.md, "Verso for AI agents").

    python3 -I mcp.py APP TOOL [JSON_ARGUMENTS]     call a tool; `tools` lists them

Starts APP's binary with --mcp (which starts the app if it is not running), says hello, makes the one call and prints
the text it answers. A picture it answers is written to /tmp/verso-mcp-<n>.png and its path printed as
`image /tmp/...`, for vm.sh to fetch.
"""
import base64
import json
import pathlib
import subprocess
import sys


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    app, tool = sys.argv[1], sys.argv[2]
    arguments = json.loads(sys.argv[3]) if len(sys.argv) > 3 else {}
    binaries = [path for path in pathlib.Path(app, "Contents", "MacOS").iterdir()
                if path.is_file() and path.suffix != ".dylib"]
    if not binaries:
        sys.exit(f"no binary in {app}/Contents/MacOS")
    server = subprocess.Popen([str(binaries[0]), "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True, bufsize=1)

    def send(message):
        server.stdin.write(json.dumps(message) + "\n")
        server.stdin.flush()

    def answer(request_id):
        for line in server.stdout:
            message = json.loads(line)
            if message.get("id") == request_id:
                return message
        sys.exit(f"the server ended (exit {server.wait()})")

    send({"jsonrpc": "2.0", "id": 1, "method": "initialize",
          "params": {"protocolVersion": "2025-06-18", "capabilities": {},
                     "clientInfo": {"name": "verso-vm", "version": "1"}}})
    answer(1)
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    if tool == "tools":
        send({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
        for listed in answer(2)["result"]["tools"]:
            print(f"{listed['name']}: {listed.get('description', '')}")
    else:
        send({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": tool, "arguments": arguments}})
        reply = answer(2)
        if "error" in reply:
            sys.exit(f"error: {reply['error'].get('message')}")
        for number, content in enumerate(reply["result"].get("content", [])):
            if content.get("type") == "image":
                path = f"/tmp/verso-mcp-{number}.png"
                pathlib.Path(path).write_bytes(base64.b64decode(content["data"]))
                print(f"image {path}")
            else:
                print(content.get("text", ""))
        if reply["result"].get("isError"):
            server.stdin.close()
            sys.exit(1)
    server.stdin.close()
    server.wait(timeout=10)


if __name__ == "__main__":
    main()
