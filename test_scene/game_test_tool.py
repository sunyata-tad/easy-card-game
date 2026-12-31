"""
游戏测试工具 — 通过 socket 与游戏 TestDriver 通信，批量执行操作序列。
AI 一次性输入操作序列 JSON，工具连续执行，返回结果 JSON + 截图。

用法：
  python game_test_tool.py '{"commands":[...]}'           # 直接传 JSON
  python game_test_tool.py -f commands.json               # 从文件读取
  python game_test_tool.py -f commands.json -o result.json # 指定输出文件
  python game_test_tool.py -p 9877 '{"commands":[...]}'   # 指定端口
  python game_test_tool.py -d <截图目录> '...'             # 指定截图目录（默认 <脚本目录>/screenshots_tool）
  python game_test_tool.py -t 120 -f batch.json           # 指定 socket 超时秒数（默认 30）

输入格式：
{
  "commands": [
    {"cmd": "click", "args": {"target": "开始游戏"}, "delay": 0.5},
    {"cmd": "get_state"}
  ],
  "screenshot": true,
  "screenshot_each_step": false,
  "stop_on_error": false
}

输出格式：
{
  "success": true,
  "results": [...],
  "errors": [],
  "game_errors": [],
  "screenshot_file": "screenshot_001.png"
}
"""
import socket
import json
import sys
import os
import struct
import base64
import time
from pathlib import Path

HOST = "127.0.0.1"
PORT_DEFAULT = 9876
TIMEOUT = 30.0
# 截图目录按脚本位置解析（不依赖 cwd）；可用 -d/--screenshot-dir 或 TEST_SCREENSHOT_DIR 覆盖
SCRIPT_DIR = Path(__file__).resolve().parent
DEFAULT_SCREENSHOT_DIR = SCRIPT_DIR / "screenshots_tool"
_ENV_SHOT_DIR = os.environ.get("TEST_SCREENSHOT_DIR")
SCREENSHOT_DIR = Path(_ENV_SHOT_DIR).resolve() if _ENV_SHOT_DIR else DEFAULT_SCREENSHOT_DIR


def send_batch(commands_data: dict, port: int = None) -> dict:
    """连接游戏 TestDriver，发送批量命令，返回结果。"""
    if port is None:
        port = int(os.environ.get("TEST_DRIVER_PORT", PORT_DEFAULT))
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.settimeout(TIMEOUT)
    try:
        sock.connect((HOST, port))
    except (ConnectionRefusedError, socket.timeout) as e:
        return {"success": False, "error": f"无法连接游戏 (端口 {port}): {e}"}

    try:
        json_bytes = json.dumps(commands_data, ensure_ascii=False).encode("utf-8")
        header = struct.pack("<I", len(json_bytes))
        sock.sendall(header + json_bytes)

        resp_len_bytes = _recv_exact(sock, 4)
        if resp_len_bytes is None:
            return {"success": False, "error": "连接断开（未收到响应长度）"}
        resp_len = struct.unpack("<I", resp_len_bytes)[0]

        resp_bytes = _recv_exact(sock, resp_len)
        if resp_bytes is None:
            return {"success": False, "error": "连接断开（未收到完整响应）"}

        response = json.loads(resp_bytes.decode("utf-8"))

        if "screenshot" in response and response["screenshot"]:
            try:
                screenshot_file = _save_screenshot(response["screenshot"])
                response["screenshot_file"] = str(screenshot_file)
            except Exception as e:
                response["screenshot_file"] = None
                response.setdefault("errors", []).append(
                    {"cmd": "screenshot", "error": f"截图保存失败（目录 {SCREENSHOT_DIR}）: {e}"}
                )
            del response["screenshot"]

        for result in response.get("results", []):
            if "screenshot" in result and result["screenshot"]:
                try:
                    step_file = _save_screenshot(result["screenshot"], prefix=f"step_{result.get('cmd', 'unknown')}")
                    result["screenshot_file"] = str(step_file)
                except Exception as e:
                    result["screenshot_file"] = None
                    response.setdefault("errors", []).append(
                        {"cmd": result.get("cmd", "unknown"), "error": f"截图保存失败: {e}"}
                    )
                del result["screenshot"]

        return response
    except Exception as e:
        return {"success": False, "error": f"通信异常: {e}"}
    finally:
        sock.close()


def _recv_exact(sock: socket.socket, n: int) -> bytes | None:
    """精确接收 n 字节。"""
    data = b""
    while len(data) < n:
        chunk = sock.recv(n - len(data))
        if not chunk:
            return None
        data += chunk
    return data


def _save_screenshot(b64_data: str, prefix: str = "screenshot") -> Path:
    """将 base64 截图保存为 PNG 文件。"""
    SCREENSHOT_DIR.mkdir(parents=True, exist_ok=True)
    timestamp = time.strftime("%Y%m%d_%H%M%S")
    filepath = SCREENSHOT_DIR / f"{prefix}_{timestamp}.png"
    img_data = base64.b64decode(b64_data)
    filepath.write_bytes(img_data)
    return filepath


def main():
    global TIMEOUT, SCREENSHOT_DIR
    usage = ("用法: python game_test_tool.py '<json>' | -f <file> [-o <output>] [-p <port>] "
             "[-d <screenshot_dir>] [-t <timeout_sec>]")
    if len(sys.argv) < 2:
        print(json.dumps({"success": False, "error": usage}, ensure_ascii=False))
        sys.exit(1)

    output_file = None
    port = None
    args = sys.argv[1:]
    for flag in ("-o", "-p", "-d", "-t"):
        if flag in args:
            idx = args.index(flag)
            if idx + 1 >= len(args):
                print(json.dumps({"success": False, "error": f"{flag} 缺少参数。{usage}"}, ensure_ascii=False))
                sys.exit(1)
            value = args[idx + 1]
            args = args[:idx] + args[idx + 2:]
            if flag == "-o":
                output_file = value
            elif flag == "-p":
                port = int(value)
            elif flag == "-d":
                SCREENSHOT_DIR = Path(value).resolve()
            else:
                TIMEOUT = float(value)

    if args[0] == "-f":
        # utf-8-sig：Windows PowerShell 5.1 的 Set-Content -Encoding UTF8 会写 BOM
        commands_data = json.loads(Path(args[1]).read_text(encoding="utf-8-sig"))
    else:
        commands_data = json.loads(args[0])

    result = send_batch(commands_data, port)

    output_str = json.dumps(result, ensure_ascii=False, indent=2)
    if output_file:
        Path(output_file).write_text(output_str, encoding="utf-8")
    print(output_str)


if __name__ == "__main__":
    main()