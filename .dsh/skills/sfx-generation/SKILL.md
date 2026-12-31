---
name: sfx-generation
description: 给卡牌项目做音频：用 numpy 合成器 + preset JSON 生成短音效（点击/抽牌/出牌/回合/受伤），改一个数字重跑即出 wav，多个 seed 出变体。配乐/BGM 是同一条链路但目前未实现，要先问用户。
---

# sfx-generation — 音效生成

> 最后核对：2026-12-31（preset 已并入 `assets/sfx/`，`tools/` 已随 D-014 入 git；成品目录当前不存在）

## 一句话

生成的是参数（preset JSON），成品由 `tools/sfx/gen_sfx.py` 编译成 wav。改一个数字重跑，全程可 diff、可回退；不接受“AI 直接吐成品音频”这条路。

## 什么时候用 / 不用

**用**：短音效（< 2 秒）——按钮点击、抽牌、出牌、回合切换、受伤、稀有度提示音、攻击命中。

**不用**：真实乐器演奏、人声、采样拼接。这些不是“调一下参数”能解决的，先跟用户说清楚再换方式。

**判断顺序**：

1. 用户明确指定了做法 → 听用户的，本 skill 不抢。
2. 用户没说，要的是短音效 → 默认走这条链路。
3. 用户要的是配乐 / BGM / 30 秒以上有起伏的曲子 → 目前没实现（见“以后扩 BGM”），先问用户这次要不要走这条，还是换别的方式。

## 落点

```
tools/sfx/gen_sfx.py                  生成器（numpy + 标准库，零第三方依赖）· 进 git
assets/sfx/presets/*.json             一个音效一个文件 · 进 git（这是素材的源码）
assets/sfx/reel.wav                   试听带（--reel 产出，给人听的，不进游戏；.gitignore 排除）
assets/audio/sfx/sfx_<name>_<nn>.wav  成品默认输出目录（脚本 DEFAULT_OUT；当前未生成，游戏内无引用）
```

工具已随 D-014（2026-12-31）入 git（早期曾刻意不入库），脚本仍通用、可以整目录拷到别的项目。**preset 必须入库**——它是这批 wav 的源码，工具丢了还能重写一个，参数丢了素材就真没了。

脚本按自身位置推算项目根，preset 默认在 `assets/sfx/presets`，用 `--presets` 可以指到别处。

## 常用命令

```powershell
# 全量：5 个 preset × 3 个 seed = 15 个 wav
python tools/sfx/gen_sfx.py

# 只改一个音效时（快，出 5 个变体）
python tools/sfx/gen_sfx.py --only draw --seeds 5

# 出一条试听带给人听
python tools/sfx/gen_sfx.py --reel assets/sfx/reel.wav

# 看有哪些 preset，不生成
python tools/sfx/gen_sfx.py --list
```

## preset 格式

```json
{
  "name": "click",
  "kind": "sfx",
  "synth": "click",
  "params": { "dur": 0.05, "f": 1850, "tau": 0.008, "ratio": 1.8 }
}
```

- `name` 必须和文件名一致（`click.json` → `name: "click"`），不一致直接报错。
- `kind` 目前只接受 `sfx`；写 `music` 会明确拒绝，不会静默出错。
- `synth` 选合成器：`draw` 扫频噪声、`play` 非谐泛音敲击、`click` 极短双正弦、`turn` 双音、`hurt` 下滑 + 软失真。
- `params` 受白名单约束：写错字段会报错并列出可用参数。**不要凭记忆写参数名**，参数白名单在 `gen_sfx.py` 的 `ALLOWED`，每个 synth 函数的 docstring 有用途说明——代码是事实源，别在文档里抄一份。

加新音效优先复用现有 synth 改参数；现有 5 种确实表达不了，才加函数（同时加 `SYNTHS` 和 `ALLOWED` 两处）。

## 音频规范（脚本强制，别绕过）

44.1kHz / 单声道 / 16bit PCM；峰值 -1 dBFS；5ms 淡入淡出；去直流；NaN 和静音检测；单条上限 2 秒。

要改这些常量就在脚本里改，**不要手改 wav** 再提交——手改过的产物没法由 preset 重建，等于把可回退能力丢了。

## 接进 Godot

- 成品默认输出到脚本 `DEFAULT_OUT`（当前项目里没有该目录/产物，也没有场景引用；要接入时再跑生成器），Godot 自动导入，默认设置就行；短音效保持 PCM，别开 vorbis（小文件压不出收益还有解码延迟）。
- **变体随机播**：用 `AudioStreamRandomizer`，把同名 3 个 seed 拖进 stream 池，设 `random_pitch` / `random_volume`（Pitch 1.0 ± 0.1、Volume 0±3dB 起步）。这一步比在代码里写随机自然，也不用写代码。
- 短音效别挂长混响尾巴：尾巴超过 300ms，快节奏战斗里几个音会糊成一片。

## 验证（做完要跑，别口头说完成）

1. 跑一遍全量：15 个 wav 全部 `-1.0 dBFS`，时长和 preset 的 `dur` 对得上（脚本会逐行打印）。
2. 抽查听：抽牌要有“唰”的高频扫过，点击要干脆不闷，受伤不能破音。
3. 定稿给用户听试听带 `reel.wav`。

**“好不好听”是用户的判断，不是你的。** 你的判断只有：符合参数、没爆音、长度对、变体之间有差异。

## 迭代流程

1. 用户描述声音 → 挑最接近的 synth，改 `dur` / 频率 / `tau`（衰减）。
2. `--only <name> --seeds 3` 快速出。
3. 出 reel 给人听。
4. 不满意就继续改数字；**不要**每次不满意就重写合成器。
5. 定稿后 preset 和 wav 一起进仓库（产物必须能重建）。

## 实测坑

- **preset 带 BOM 会炸**：Windows 记事本 / `Set-Content -Encoding utf8` 存的 JSON 带 BOM，`json.load` 直接报错。脚本已用 `utf-8-sig` 读，别改回去。
- **控制台中文乱码**：PowerShell 显示 UTF-8 会乱码，以脚本写入的文件和报错文本为准，别从滚动输出里复制参数。
- **参数报错不是 bug**：白名单不认就报错，这是防止 AI 编参数的设计，按提示改。
- **pip 装不了包**（本机 pypi 不通）：新合成器只能用 numpy + 标准库，不要写 `import scipy`。
- **> 2 秒被拒**：这说明需求其实是 BGM，不是音效——先跟用户确认，别偷偷把上限调大。

## 以后扩 BGM 要补的三样

`kind: music` 现在没有实现。真要接，按这个顺序补：

1. 音高层：`notes` 用 MIDI 音高 + 时值；音色先用 Karplus-Strong 拨弦和简单 FM 琴，几十行 numpy 够用。
2. 结构层：`tempo` + `sections`（小节数、和弦进行），循环长度写死在 preset 里。
3. 无缝循环：渲染完把尾部混响叠回开头再归一化，否则循环点有“咔”一声。

在没做这三样之前，不要说“支持配乐”。

## 硬规则

- 不覆盖用户手画、手选的素材；新增就新增，旧的别动。
- 不改 `assets/` 下已有的非音效资源。
- 不 commit / 不 push，除非用户明确说。
- 产物必须能由 preset 重建；手改过的 wav 不接受。
- 只在这个范围里用：音频。图、SVG、UI 走别的链路。

## 相关

- `tools/sfx/gen_sfx.py` —— 事实源：合成器实现 + 参数白名单 + 输出规范
- `assets/sfx/presets/` —— 现有 5 个 preset 可直接对照
