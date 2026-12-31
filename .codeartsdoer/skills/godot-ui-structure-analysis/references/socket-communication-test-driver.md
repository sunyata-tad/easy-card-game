# Socket 通信测试驱动

Python ↔ Godot TCP 通信，替代文件通信的竞态条件问题（文件通信~50%失败率）。

## 协议

- 端口：9876（默认），可通过环境变量 `TEST_DRIVER_PORT` 或工具 `-p` 参数配置
- 帧格式：`[4字节小端长度][JSON数据]`
- Python端用 `struct.pack("<I", len)` / `struct.unpack("<I", data)` （小端）
- GDScript端用 `encode_u32` / `decode_u32`（小端，与Python `<I` 匹配）

## 批量命令执行

AI一次性发送操作序列，游戏连续执行，返回所有结果：

```json
{
  "commands": [
    {"cmd": "click", "args": {"target": "开始游戏"}, "delay": 0.5},
    {"cmd": "wait_stable", "args": {"max_wait": 5.0}},
    {"cmd": "get_state"}
  ],
  "screenshot": true,
  "screenshot_each_step": false,
  "stop_on_error": false
}
```

### 批量选项

| 选项 | 说明 |
|------|------|
| `screenshot` | 批量执行完后截一张图 |
| `screenshot_each_step` | 每步执行后截图（结果中每个entry含screenshot字段） |
| `stop_on_error` | 某步失败即停止后续命令（默认false，继续执行） |

### 响应格式

```json
{
  "success": true,
  "results": [{"cmd": "click", "success": true, "data": "..."}],
  "errors": [],
  "game_errors": []
}
```

## 新增命令

### wait_stable — 等待场景稳定

连续N帧场景名不变且有效则认为稳定，用于替代硬等wait：

```json
{"cmd": "wait_stable", "args": {"max_wait": 5.0, "stable_frames": 3}}
```

### get_errors — 获取游戏错误日志

返回自上次调用以来的错误日志并清空：

```json
{"cmd": "get_errors"}
```

## get_state 增强

战斗场景中手牌信息包含完整效果数据：

```json
{
  "name": "烈斩",
  "cost": 2,
  "type": "attack",
  "target_type": "single_enemy",
  "description": "造成26点伤害",
  "effects": [...]
}
```

`target_type` 字段让AI知道是否需要选目标（single_enemy需要，self不需要）。

## GDScript实现要点

```gdscript
# TestDriver autoload
const SOCKET_PORT_DEFAULT := 9876
var _server: TCPServer = null
var _client: StreamPeerTCP = null
var _recv_buffer := PackedByteArray()
var _error_log: Array = []

func _start_socket_server() -> void:
    var port_str := OS.get_environment("TEST_DRIVER_PORT")
    var port := port_str.to_int() if port_str.is_valid_int() else SOCKET_PORT_DEFAULT
    _server = TCPServer.new()
    _server.listen(port)

func _poll_socket() -> void:
    # 接受新连接
    if _client == null or _client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
        _client = _server.take_connection()
    # 处理现有连接
    if _client and _client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
        _client.poll()  # 关键：每帧必须调用，刷新发送缓冲区
        var available := _client.get_available_bytes()
        if available > 0:
            _recv_buffer.append_array(_client.get_data(available)[1])
            _try_process_socket_command()

func _execute_socket_batch(cmd: Dictionary) -> void:
    var commands: Array = cmd.get("commands", [])
    var stop_on_error: bool = cmd.get("stop_on_error", false)
    var screenshot_each_step: bool = cmd.get("screenshot_each_step", false)
    for c in commands:
        var result := await _execute_command(c.get("cmd", ""), c.get("args", {}))
        if screenshot_each_step:
            result["screenshot"] = Marshalls.raw_to_base64(
                get_viewport().get_texture().get_image().save_png_to_buffer())
        if not result.success and stop_on_error:
            break
        await get_tree().create_timer(c.get("delay", 0.3)).timeout
```

## 三个关键陷阱

1. **struct字节序** — Python `struct.pack("<I")` 小端必须匹配 GDScript `encode_u32` 小端。用 `>I` 大端会导致长度前缀解码出巨大错误值，GDScript永远等待数据不完整→通信超时。

2. **StreamPeerTCP.poll()** — 每帧必须调用 `_client.poll()`，否则 `put_data` 的数据停留在内存缓冲区无法刷新到网络，Python端收不到响应→超时。

3. **autoload解析错误致socket未启动** — test_driver.gd有任何GDScript语法错误（如行尾多余引号、缩进错误）会导致autoload加载失败，socket服务器从未启动，Python端连接被拒绝。用 `--headless --quit-after` 启动检查日志中的SCRIPT ERROR。

## Python工具端

```python
# game_test_tool.py
def send_batch(commands_data: dict, port: int = None) -> dict:
    port = port or int(os.environ.get("TEST_DRIVER_PORT", 9876))
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.connect(("127.0.0.1", port))
    json_bytes = json.dumps(commands_data, ensure_ascii=False).encode("utf-8")
    sock.sendall(struct.pack("<I", len(json_bytes)) + json_bytes)
    # 接收响应...
```

## 与文件通信的对比

| 维度 | 文件通信 | Socket通信 |
|------|---------|-----------|
| 可靠性 | ~50%失败（竞态条件） | 可靠 |
| 原因 | Write写入时游戏进程读取到不完整JSON | TCP保证有序完整传输 |
| 批量 | 不支持 | 原生支持 |
| 截图 | 需额外命令 | 内嵌在响应中 |
| 错误捕获 | 仅命令失败 | game_errors字段 |

## git提交边界

- **提交到git**：`test_driver.gd`（游戏侧接口，socket服务器+命令实现）
- **不提交到git**：`game_test_tool.py`（外部工具）、`game_test_skill.md`（测试规范文档）、`game_cli.py`（旧工具）
