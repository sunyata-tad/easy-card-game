"""
游戏 CLI 工具：支持逐步发送单个命令到持续运行的游戏进程。
用法：
  python game_cli.py start              # 启动游戏（保持运行）
  python game_cli.py stop               # 停止游戏
  python game_cli.py ping               # 测试通信
  python game_cli.py state              # 获取状态
  python game_cli.py buttons            # 列出按钮
  python game_cli.py click "开始游戏"   # 点击按钮
  python game_cli.py dice 0             # 选骰子
  python game_cli.py play "重斩"        # 出牌
  python game_cli.py shot name          # 截图
  python game_cli.py wait 2.0           # 等待
  python game_cli.py key enter          # 按键
  python game_cli.py inspect "path" "props"  # 检查节点
"""
import json
import time
import os
import sys
import subprocess
from pathlib import Path

USER_DIR = Path(os.environ.get('APPDATA', '')) / "Godot" / "app_userdata" / "card"
CMD_FILE = USER_DIR / "test_cmd.json"
RESULT_FILE = USER_DIR / "test_result.json"
PID_FILE = USER_DIR / "game_pid.txt"
GODOT_EXE = r"D:\游戏开发\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe"
PROJECT_PATH = r"D:\游戏开发\项目文件\card"

def send(cmd, args=None, delay=0.5):
    if args is None:
        args = {}
    if RESULT_FILE.exists():
        RESULT_FILE.unlink()
    if CMD_FILE.exists():
        CMD_FILE.unlink()
    USER_DIR.mkdir(parents=True, exist_ok=True)
    CMD_FILE.write_text(json.dumps({"cmd": cmd, "args": args, "delay": delay}, ensure_ascii=False), encoding='utf-8')
    for _ in range(300):
        time.sleep(0.1)
        if RESULT_FILE.exists():
            try:
                content = RESULT_FILE.read_text(encoding='utf-8')
            except Exception:
                continue
            if not content.strip():
                continue
            try:
                result = json.loads(content)
            except json.JSONDecodeError:
                continue
            RESULT_FILE.unlink()
            return result
    return {"success": False, "error": "timeout"}

LOG_FILE = USER_DIR / "game_stdout.log"

def start():
    if PID_FILE.exists():
        pid = int(PID_FILE.read_text().strip())
        try:
            os.kill(pid, 0)
            print(json.dumps({"success": True, "msg": "游戏已在运行", "pid": pid}, ensure_ascii=False))
            return
        except (OSError, ProcessLookupError):
            pass
    log_fp = open(LOG_FILE, "w", encoding="utf-8", errors="replace")
    proc = subprocess.Popen([GODOT_EXE, "--path", PROJECT_PATH], stdout=log_fp, stderr=subprocess.STDOUT)
    PID_FILE.write_text(str(proc.pid))
    time.sleep(4)
    print(json.dumps({"success": True, "pid": proc.pid, "log": str(LOG_FILE)}, ensure_ascii=False))

def stop():
    # 只杀 game_cli 启动的进程树（/T 杀子进程），绝不杀编辑器
    if PID_FILE.exists():
        pid = int(PID_FILE.read_text().strip())
        # /T 杀进程树（console exe 启动的 win64 子进程），/F 强制
        subprocess.run(f"taskkill /F /T /PID {pid}", shell=True, capture_output=True)
        PID_FILE.unlink()
        print(json.dumps({"success": True, "msg": "已停止测试进程", "pid": pid}, ensure_ascii=False))
    else:
        print(json.dumps({"success": False, "error": "无 PID 文件"}, ensure_ascii=False))

def main():
    if len(sys.argv) < 2:
        print("用法: python game_cli.py <command> [args...]")
        return
    cmd = sys.argv[1]
    if cmd == "start":
        start()
        return
    if cmd == "stop":
        stop()
        return
    if cmd == "logs":
        tail = int(sys.argv[2]) if len(sys.argv) > 2 else 50
        if LOG_FILE.exists():
            lines = LOG_FILE.read_text(encoding="utf-8", errors="replace").splitlines()
            for line in lines[-tail:]:
                print(line)
        else:
            print("无日志文件")
        return
    
    delay = 0.5
    if cmd == "ping":
        r = send("ping", delay=0.2)
    elif cmd == "state":
        r = send("get_state", delay=0.3)
    elif cmd == "buttons":
        r = send("list_buttons", delay=0.3)
    elif cmd == "click":
        r = send("click", {"target": sys.argv[2]}, 1.0)
    elif cmd == "dice":
        r = send("select_dice", {"index": int(sys.argv[2])}, 1.0)
    elif cmd == "enemy_dice":
        r = send("select_enemy_dice", {"enemy_index": int(sys.argv[2]), "slot_index": int(sys.argv[3])}, 1.0)
    elif cmd == "play":
        r = send("play_card", {"card_name": sys.argv[2]}, 2.0)
    elif cmd == "shot":
        name = sys.argv[2] if len(sys.argv) > 2 else "cli_shot"
        r = send("screenshot", {"path": "user://cli_shot.png"}, 0.2)
        if r.get("success"):
            src = USER_DIR / "cli_shot.png"
            dst = Path(__file__).parent / "screenshots_cli" / f"{name}.png"
            dst.parent.mkdir(exist_ok=True)
            if src.exists():
                import shutil
                shutil.copy2(src, dst)
                r["path"] = str(dst)
    elif cmd == "wait":
        r = send("wait", {"time": float(sys.argv[2])}, 0)
    elif cmd == "key":
        r = send("press_key", {"key": sys.argv[2]}, 0.5)
    elif cmd == "inspect":
        props = sys.argv[3].split(",") if len(sys.argv) > 3 else []
        r = send("inspect", {"node_path": sys.argv[2], "props": props}, 0.2)
    elif cmd == "capture":
        text = sys.argv[2]
        count = int(sys.argv[3]) if len(sys.argv) > 3 else 30
        interval = int(sys.argv[4]) if len(sys.argv) > 4 else 2
        seq_dir = f"user://capture_seq/"
        r = send("click_and_capture", {"text": text, "count": count, "frame_interval": interval, "dir": seq_dir}, 0.2)
        if r.get("success"):
            import shutil
            src_dir = USER_DIR / "capture_seq"
            dst_dir = Path(__file__).parent / "screenshots_capture"
            dst_dir.mkdir(exist_ok=True)
            for f in sorted(src_dir.glob("frame_*.png")):
                shutil.copy2(f, dst_dir / f.name)
            r["path"] = str(dst_dir)
    else:
        print(f"未知命令: {cmd}")
        return
    print(json.dumps(r, ensure_ascii=False, indent=2))

if __name__ == "__main__":
    main()