# 标签化调试print验证游戏机制

复杂游戏机制（对拼抵消、拦截等）无法仅通过 state 命令验证时，用带统一前缀的 print 日志在结算流程中输出关键决策点，然后通过 `python game_cli.py logs` 检查。

## 模式

```gdscript
print("[CLASH] clash_pairs=%d unlinked=%d total_plays=%d" % [...])
print("[CLASH] pair: %s(dmg=%d,spd=%d,is_player=%d) vs %s(dmg=%d,spd=%d,is_player=%d)" % [...])
print("[CLASH] resolve: %s(dmg=%d→%d) vs %s(dmg=%d→%d)" % [...])
print("[CLASH] intercept: %s(spd=%d) intercepts %s(spd=%d)" % [...])
```

## 要点

- **统一前缀**（如 `[CLASH]`）：便于在日志中快速定位相关行，与其他日志区分
- **输出决策链**：不只输出结果，还输出中间决策（检测到几对、每对的具体数值、最终实际伤害），便于定位逻辑错误
- **bool 用 int() 包装**：GDScript 中 `true/false` 不能直接用 `%d` 格式化，须 `int(flag)`
- **验证后可保留**：调试日志量小且有标签前缀，保留不影响性能，后续调试可复用
- **配合 logs 命令**：`python game_cli.py logs 30` 查看最近30行日志，确认机制行为符合预期

## 典型验证流程

1. 在结算函数中加 `[TAG]` 前缀 print
2. 重启游戏执行测试操作
3. `python game_cli.py logs 30` 查看输出
4. 确认决策链与预期一致（如"检测到1对对拼→伤害14vs5→实际9vs0"）
