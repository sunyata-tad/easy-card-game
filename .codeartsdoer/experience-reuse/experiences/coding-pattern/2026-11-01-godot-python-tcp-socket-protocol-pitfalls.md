---
id: 2026-11-01-godot-python-tcp-socket-protocol-pitfalls
title: GDScript-Python TCP socket通信的两个协议陷阱：字节序与poll()
category: coding-pattern
nature: pitfall
created_at: 2026-11-01T23:16:58
updated_at: 2026-11-01T23:16:58
tags: [godot, python, socket, tcp, byte-order, poll]
keywords: [StreamPeerTCP, poll, encode_u32, decode_u32, struct, byte-order, little-endian, big-endian, socket-timeout, put_data, TCPServer, take_connection, length-prefix]
problem_patterns: [byte-order-mismatch-causes-timeout, missing-poll-causes-response-stuck-in-buffer]
source_sessions: [ses_e6866b629ffew0idwCPCHruTwe]
project: card
severity: high
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-11-01-godot-autoload-parse-error-socket-refused]
---

# GDScript-Python TCP socket 通信的两个协议陷阱：字节序与 poll()

## Scenario

在 Godot 游戏内用 `TCPServer` + `StreamPeerTCP` 实现 autoload 测试驱动，外部 Python 客户端通过长度前缀帧协议（4 字节长度 + JSON 载荷）与之通信。socket 服务器已正常监听端口 9876，Python 能成功 `connect`，但发送命令后**永远收不到响应**，最终 `timed out`。

这种"连接成功但通信超时"的症状有两个独立的、非显而易见的根因，经常同时出现且症状相同，必须逐一排查。

## Key Signals

- **信号 1（字节序不匹配）**：Python `connect` 成功，`sendall` 不报错，但 `_recv_exact(sock, 4)` 永远阻塞直到超时。GDScript 端 `decode_u32` 解析出的长度值是天文数字（如大端序数据被按小端解释），`_recv_buffer.size() >= 4` 通过但等待一个永远凑不齐的巨大长度。
- **信号 2（缺少 poll）**：字节序已修正后，GDScript 端能正确解析命令并执行（可通过游戏内 print 确认），`_send_socket_response` 调用了 `_client.put_data()`，但 Python 端 `_recv_exact` 仍然超时。响应数据停留在 Godot 的发送缓冲区，从未进入操作系统网络栈。
- **共同症状**：`socket.timeout: timed out`，无法从超时本身区分是哪个根因。

## Essence

### 陷阱 1：GDScript `encode_u32`/`decode_u32` 是小端序，Python `struct` 默认大端

长度前缀帧协议两端必须使用相同字节序。GDScript 的 `PackedByteArray.encode_u32(offset, value)` 和 `decode_u32(offset)` **固定使用小端序**（little-endian），无法指定。Python `struct.pack(">I", len)` 使用大端序（`>` = big-endian, `I` = unsigned int）。

当 Python 发送大端序长度前缀，GDScript 按小端解码：
- 实际长度 50（`0x00000032`）→ Python 发送字节 `[0x00, 0x00, 0x00, 0x32]`
- GDScript `decode_u32` 小端解释 → `0x32000000` = 838860800

GDScript 等待 838MB 数据，永远凑不齐，Python 端等待响应也永远超时。

**正确做法**：Python 端用小端序匹配 GDScript：
```python
header = struct.pack("<I", len(json_bytes))  # < = little-endian
resp_len = struct.unpack("<I", resp_len_bytes)[0]
```

### 陷阱 2：Godot 4 `StreamPeerTCP` 必须每帧手动 `poll()` 刷新发送缓冲区

Godot 4 的 `StreamPeerTCP` 不会自动刷新发送缓冲区。`put_data()` 只是把数据放入内部缓冲，必须调用 `poll()` 才会把缓冲区数据实际推送到网络栈。

若 `_process(delta)` 中只调用 `get_available_bytes()` 读取数据、执行命令、`put_data()` 写入响应，但**从不调用 `_client.poll()`**，则：
- 接收方向：`get_available_bytes()` 似乎能工作（因为 OS 接收缓冲区有数据可读），但**不可靠**，官方文档要求 poll 后再读。
- 发送方向：`put_data()` 的数据永远停留在 Godot 内存缓冲，Python 端收不到任何字节 → 超时。

**正确做法**：在每帧处理连接时，无论是否有数据收发，都调用 `_client.poll()`：
```gdscript
func _poll_socket() -> void:
    if _server == null:
        return
    # 接受新连接
    if _client == null or _client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
        var new_peer := _server.take_connection()
        if new_peer != null and new_peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
            _client = new_peer
            _recv_buffer.clear()
    # 处理现有连接
    if _client and _client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
        _client.poll()  # ← 关键：每帧刷新收发缓冲区
        var available := _client.get_available_bytes()
        if available > 0:
            var data := _client.get_data(available)
            if data[0] == OK:
                _recv_buffer.append_array(data[1])
                _try_process_socket_command()
```

## Approach

实现 GDScript-Python TCP 长度前缀帧协议的检查清单：

1. **字节序对齐**：两端必须使用相同字节序。推荐统一用小端序（匹配 GDScript `encode_u32`/`decode_u32`）。
   - GDScript：`header.encode_u32(0, len)` / `header.decode_u32(0)`
   - Python：`struct.pack("<I", len)` / `struct.unpack("<I", bytes)[0]`
2. **每帧 poll**：在 `_process` 中处理 `StreamPeerTCP` 前，先调用 `_client.poll()`，无论是否有数据。
3. **状态检查**：`poll()` 后用 `get_status()` 判断连接是否仍为 `STATUS_CONNECTED`，断开则清理 `_client`。
4. **响应发送**：`put_data(header)` + `put_data(payload)` 后，下一帧的 `poll()` 才会真正发送。若需要立即发送，可在 `put_data` 后立即 `poll()`。
5. **超时设置**：Python 端 `sock.settimeout()` 要大于 GDScript 端处理命令的最大耗时（含 `await` 延时）。

## Faster Next Time

- **"连接成功但超时"先查字节序**：用 Wireshark 或 Python 端打印发送的原始字节，与 GDScript `decode_u32` 结果对比。若 GDScript 解出的长度是天文数字，就是字节序问题。
- **字节序修正后仍超时，查 poll()**：在 GDScript 的 `_process` 中搜索 `poll()` 调用。若处理 `StreamPeerTCP` 的代码块内没有 `poll()`，这就是根因。
- **用游戏内 print 确认命令是否到达**：在 `_execute_command` 入口打印 `action`，若 print 出现但 Python 仍超时，说明命令已接收执行，问题在响应发送（poll）；若 print 不出现，说明命令未正确接收（字节序）。
- **GDScript 端协议实现参考**：长度前缀帧 = `encode_u32(0, payload.size())` 写 4 字节 + `put_data(payload)` 写 JSON。Python 端镜像：`recv(4)` → `unpack("<I")` → `recv(len)`。

## Applicability Boundaries

- **适用**：Godot 4（GDScript）作为 TCP 服务器，Python（或其他语言）作为客户端，使用长度前缀帧协议。
- **适用**：任何使用 `StreamPeerTCP` 进行双向通信的 Godot 4 场景（不仅限于 Python 客户端）。
- **不适用**：Godot 3 —— `StreamPeerTCP` 的 API 行为不同，poll 机制可能不同。
- **不适用**：使用 `WebSocketPeer` —— WebSocket 协议自带帧格式，无需手动长度前缀，且 poll 机制不同。
- **不适用**：连接被拒绝（端口未监听）—— 那是 autoload 加载/服务器启动问题，参见 `2026-11-01-godot-autoload-parse-error-socket-refused`。

## Evidence or Examples

本项目（card）的实际修复：

**陷阱 1 修复**（`test_scene/game_test_tool.py`）：
```python
# 修复前（大端序，与 GDScript 不匹配）
header = struct.pack(">I", len(json_bytes))
resp_len = struct.unpack(">I", resp_len_bytes)[0]

# 修复后（小端序，匹配 GDScript encode_u32/decode_u32）
header = struct.pack("<I", len(json_bytes))
resp_len = struct.unpack("<I", resp_len_bytes)[0]
```

**陷阱 2 修复**（`scripts/test/test_driver.gd` 的 `_poll_socket`）：
```gdscript
# 修复前：从未调用 poll()，put_data 数据停留在内存
if _client and _client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
    var available := _client.get_available_bytes()
    # ... 直接读数据，无 poll

# 修复后：每帧先 poll() 刷新收发缓冲区
if _client and _client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
    _client.poll()  # ← 新增
    var available := _client.get_available_bytes()
    # ... 读数据
```

**验证结果**：两个修复都应用后，Python ping 返回 `{"success": true, "data": "pong"}`，批量命令（get_state + list_buttons + screenshot）全部成功，截图保存 246KB。

**诊断顺序教训**：本会话先发现陷阱 1（字节序）并修复，但超时依旧，才进一步定位到陷阱 2（poll）。两个陷阱症状完全相同（timed out），若一开始就同时检查两项，可省去一次重启验证循环。