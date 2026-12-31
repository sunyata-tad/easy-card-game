# 跨UI上下文的变换残留

节点复用时，变换属性（rotation/scale/pivot_offset）从一个上下文带入下一个，导致位置/外观异常。

## 已知实例

### 1. 手牌扇形 rotation 带入结算动画
手牌卡牌有扇形布局的 rotation（如 ±9°），结算动画直接使用卡牌节点未重置 rotation，导致结算显示倾斜。
**修复**：结算动画的重新定位函数必须显式重置 `rotation_degrees = 0`。

### 2. pivot_offset 被骰子预览清零后未恢复（2026-11-02）
`_show_dice_card_preview` 把卡牌 `pivot_offset` 设为 `Vector2.ZERO` 方便计算 global_position（注释："pivot_offset=ZERO: global_position 即渲染左上角，不受 scale 影响"）。卡牌从骰子卸载回手牌时，`_reclaim_card_node_from_dice` 调用 `reset_state_only()` 恢复了 scale 和 rotation，但**没有恢复 pivot_offset**。卸载回手牌的卡牌 pivot_offset 仍是 (0,0)，rotation 绕左上角旋转而非底边中点 (80,210)，导致位置偏移 (46.76, 51.65)。

**症状**：卸载后卡牌位置偏移，但 position/rotation/scale 看起来都正确。
**诊断方法**：
1. `dump_tree` 检查 gpos，计算偏移量 = `gpos - parent.gpos - position`
2. 用 `inspect` 检查 `pivot_offset`、`rotation_degrees`、`scale`、`position`、`global_position`
3. 对比正常卡牌和异常卡牌的属性差异——发现异常卡牌 `pivot_offset = (0,0)` 而正常卡牌 `pivot_offset = (80,210)`
4. 用公式验证：偏移 = `pivot - R(rotation)·S(scale)·pivot`，与实测偏移量完全匹配即确认根因

**修复**：在 `reset_state_only()` 中添加 `pivot_offset = Vector2(size.x / 2.0, size.y)` 恢复到底边中点。

**教训**：`reset_state_only()` 的职责是"重置到原始状态"，必须重置**所有**被其他上下文修改过的变换属性，包括 pivot_offset。grep `pivot_offset` 的所有赋值点，确认每个修改点都有对应的恢复点。

## 修复原则

重新定位/回收函数必须重置**所有**变换属性，不能只重置部分：
- `position`（通常由布局系统处理）
- `rotation_degrees`
- `scale`
- `pivot_offset`（最易遗漏——它不影响 rotation=0 时的位置，但 rotation≠0 时偏移巨大）

## 诊断流程

1. `dump_tree` 查看异常节点的 `gpos`，计算 `gpos - parent.gpos - position` 偏移量
2. 偏移量不为零 → 有 pivot_offset 或 transform 残留
3. `inspect` 对比正常节点和异常节点的 `pivot_offset`/`rotation_degrees`/`scale`
4. 找到差异属性 → grep 该属性的所有赋值点 → 确认哪个上下文修改后未恢复
5. 在回收/重置函数中添加恢复代码
