#!/usr/bin/env python3
"""Quick ACP test against live OpenCode."""
import asyncio, json, sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

async def main():
    proc = await asyncio.create_subprocess_exec(
        os.path.expanduser("~/.opencode/bin/opencode"), "acp",
        stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
        cwd=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    )

    async def send(method, params, req_id):
        msg = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}) + "\n"
        proc.stdin.write(msg.encode())
        await proc.stdin.drain()

    async def recv():
        line = await asyncio.wait_for(proc.stdout.readline(), timeout=10)
        return json.loads(line.decode())

    # 1. Initialize
    await send("initialize", {
        "protocolVersion": 1,
        "capabilities": {"prompts": {}, "sessions": {}},
        "clientInfo": {"name": "test-client", "version": "0.1.0"}
    }, 1)
    resp = await recv()
    print("=== INITIALIZE ===")
    print(json.dumps(resp, indent=2))

    # 2. Session new
    await send("session/new", {
        "cwd": os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
        "mcpServers": []
    }, 2)
    resp = await recv()
    print("\n=== SESSION/NEW ===")
    print(json.dumps(resp, indent=2))

    session_id = resp.get("result", {}).get("sessionId")
    if not session_id:
        print("FAILED: no sessionId")
        proc.terminate()
        return

    # 3. Set model — may get notifications before the actual response
    await send("session/set_model", {
        "sessionId": session_id,
        "modelId": "google/gemini-3-pro-preview"
    }, 3)
    print("\n=== SET MODEL ===")
    while True:
        resp = await recv()
        if resp.get("id") == 3:
            print(f"RESPONSE: {json.dumps(resp, indent=2)}")
            break
        else:
            print(f"NOTIFICATION: {resp.get('method', '?')}")


    # 4. Prompt (simple)
    await send("session/prompt", {
        "sessionId": session_id,
        "prompt": [{"type": "text", "text": "Say hello in exactly 3 words. No tools."}]
    }, 4)

    print("\n=== PROMPT STREAM ===")
    while True:
        try:
            line = await asyncio.wait_for(proc.stdout.readline(), timeout=30)
            if not line:
                break
            msg = json.loads(line.decode())
            # Check if it's the final response
            if msg.get("id") == 4:
                print(f"DONE: {json.dumps(msg, indent=2)}")
                break
            # Notification
            update = msg.get("params", {}).get("update", {})
            utype = update.get("sessionUpdate", "?")
            if utype == "agent_message_chunk":
                text = update.get("content", {}).get("text", "")
                print(f"TEXT: {text}", end="", flush=True)
            elif utype == "tool_call":
                print(f"\nTOOL: {update.get('title')} [{update.get('status')}]")
            elif utype == "tool_call_update":
                print(f"TOOL_UPDATE: {update.get('toolCallId')} [{update.get('status')}]")
            else:
                print(f"\n[{utype}]")
        except asyncio.TimeoutError:
            print("\nTIMEOUT")
            break

    proc.terminate()

asyncio.run(main())
