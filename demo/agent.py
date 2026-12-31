# The agent of the demo: fills in the order form through Cua Driver, in the background.
#   agent.py <pid> <name> <cups>
import json, os, re, subprocess, sys, time

pid, name, cups = int(sys.argv[1]), sys.argv[2], int(sys.argv[3])
driver = subprocess.Popen([os.path.expanduser("~/.local/bin/cua-driver"), "mcp", "--legacy-mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
count = 0

def ask(method, params, answer=True):
    global count
    count += 1
    driver.stdin.write(json.dumps({"jsonrpc": "2.0", "method": method, "params": params, **({"id": count} if answer else {})}) + "\n")
    driver.stdin.flush()
    while answer:
        reply = json.loads(driver.stdout.readline())
        if reply.get("id") == count:
            return reply.get("result", reply)

def tool(tool_name, **arguments):
    result = ask("tools/call", {"name": tool_name, "arguments": arguments})
    if os.environ.get("SHOW"):
        print(tool_name, json.dumps(result.get("structuredContent", result), ensure_ascii=False)[:700])
    return result.get("structuredContent") or {}

ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "demo", "version": "1"}})
ask("notifications/initialized", {}, answer=False)
if os.environ.get("TOOLS"):
    print([t["name"] for t in ask("tools/list", {})["tools"]])
window = tool("list_windows", pid=pid)["windows"][0]["window_id"]

def press(label):
    state = tool("get_window_state", pid=pid, window_id=window)
    line = next(l for l in state["tree_markdown"].splitlines() if re.search(rf"AX(Button|TextField)\b.*\b{label}\b", l))
    return state["snapshot_id"] + ":" + re.search(r"\[([^\]\s]+)\]", line).group(1)

field = press("Name")
tool("type_text", pid=pid, window_id=window, element_token=field, text=name)
for label in ["More"] * cups + ["Order"]:
    button = press(label)
    tool("click", pid=pid, window_id=window, element_token=button)
    time.sleep(0.25)
driver.stdin.close()
