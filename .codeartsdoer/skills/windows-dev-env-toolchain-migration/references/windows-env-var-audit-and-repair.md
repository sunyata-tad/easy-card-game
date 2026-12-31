# Windows 环境变量体检与修复

适用场景：用户说"帮我修一下 PATH 里的坏项""看看我的环境变量有没有无效项/失效项/别的问题"——不涉及卸载安装，只做体检 + 精准修复。

## 1. 一次性体检（只读，批量并行）

```powershell
# PATH 逐项存在性（Machine 和 User 各跑一次）
$u=[Environment]::GetEnvironmentVariable("Path","User"); $i=0
$u -split ";" | ForEach-Object { $i++; $e = if($_ -eq ""){"<EMPTY>"} elseif(Test-Path $_){"OK"}else{"MISSING"}; "{0,2} {1,-8} {2}" -f $i,$e,$_ }
```

```powershell
# 变量值是否指向存在的路径（值里带 ; 的先去尾分号）
$u=Get-ItemProperty "HKCU:\Environment"
$u.PSObject.Properties | ForEach-Object { if($_.Name -ne "Path"){ $v=$_.Value; "{0} = [{1}]" -f $_.Name,$v } }
```

```powershell
# 合并 Machine+User 查重复（TrimEnd("\") 归一化后小写比较）
$all=(($m+";"+$u) -split ";") | Where-Object {$_ -ne ""}
$seen=@{}; $all | ForEach-Object { $k=$_.TrimEnd([char]92).ToLower(); if($seen.ContainsKey($k)){"DUPLICATE: $_"}else{$seen[$k]=$true} }
```

判读规则：
- `MISSING` = 目录当前不存在
- 值为单字母（如 `D`）= 原路径被分号拆坏，典型 `D;\Program Files\xxx`
- 以 `\` 开头（`\Program Files\Microsoft VS Code\bin`）= 依赖当前盘符的相对路径，只有当前盘是 D 时才碰巧可用；`where` 能命中不代表换盘目录仍可用
- `C:\WINDOWS\System32\OpenSSH` 与 `...\OpenSSH\`、`WindowsPowerShell\v1.0` 与 `...\v1.0\` = 同目录写两次的重复项

## 2. 分类处理（实测判断链）

| 症状 | 判定动作 | 处理 |
|---|---|---|
| 路径 MISSING 且注册表无卸载项、候选目录都不存在 | 软件已卸载（Ollama/IntelliJ/Xshell/Xftp/Android SDK） | 删 PATH 项 |
| 路径 MISSING 但软件在别处（VS Code 实际在 `D:\Program Files`） | 用 `Get-Command <cmd>` + 候选目录 Test-Path 定位真路径 | 改为绝对路径，删掉相对写法 |
| JAVA_HOME 指向不存在的 JDK | 跑 `java -version` 看实际版本，再找真实 JDK 根（`bin\java.exe` 存在即根） | 改 JAVA_HOME 对齐实际 |
| 变量名含空格、值带尾分号（如 `IntelliJ IDEA Community Edition`） | 没有任何程序会读这种名字 | 删除 |
| IDE 的 `*_VM_OPTIONS` 指向不存在的 `激活包\jetbra\vmoptions\*.vmoptions` | 程序目录整体不存在 | 删变量 |
| 第三方宏/脚本变量（如键鼠工具的 `XiuMaster_v1_run_lua_*`） | 值不是路径 | 保留 |
| 机器级 `TEMP=C:\WINDOWS\TEMP`、`USERNAME=SYSTEM` | 系统默认/非标准但进程内会被覆盖（`$env:USERNAME` 仍是 zjm） | 只报告不动 |
| 注册表卸载项在但程序目录已删（Xftp/Xshell） | 残留卸载项 | 报告，不擅自清卸载注册表 |

## 3. 修复顺序

1. 备份：`reg export "HKCU\Environment" ...` + `reg export "HKLM\...\Session Manager\Environment" ...`（HKLM 导出不需要提权）
2. 用户级先改：删无效变量、修路径型变量、重建 User PATH（无 UAC）
3. 系统级后改：写脚本 → UAC 提权执行 → 读回日志

PATH 重建用 `ArrayList` 保序，删除项用白名单/黑名单，重复项用 `TrimEnd("\")` 归一化去重，**不要排序**。

```powershell
$remove = @("D:\path\to\dead1","D:\path\to\dead2")
$list = New-Object System.Collections.ArrayList
foreach($it in ($p -split ";")){
  $t=$it.Trim(); if($t -eq ""){continue}
  if($remove -contains $t){continue}
  if(-not ($list -contains $t)){ [void]$list.Add($t) }
}
$idx = $list.IndexOf("<锚点路径>"); if($idx -ge 0){ $list.Insert($idx+1,"<新路径>") } else { [void]$list.Add("<新路径>") }
```

## 4. 系统级提权脚本（纯 ASCII）

- 脚本写到用户 TEMP 的**绝对路径**（提权后 `$env:TEMP` 会变成 `C:\WINDOWS\TEMP`）
- 脚本内把结果 `Out-File` 到固定的用户 TEMP 日志路径，父进程执行完 `Get-Content` 读回
- 中文路径不要写字面量：匹配用 `-like "*xft*"`，构造用 `[string][char]0x7A0B + [string][char]0x5E8F`（"程序"）
- 反斜杠用 `$bs=[char]92` 拼，避免 shell 层路径转换

```powershell
Start-Process powershell -ArgumentList @("-NoProfile","-ExecutionPolicy","Bypass","-File","C:\Users\<you>\AppData\Local\Temp\fix-machine-env.ps1") -Verb RunAs -Wait
```

## 5. 验证闭环

- 合并 Machine+User 再跑一次逐项存在性 + 重复检测，期望全 `OK` 无 `DUPLICATE`
- 重建 PATH 后跑关键命令版本：`node -v`、`npm -v`、项目 CLI（如 `dsh --version`）、`code` 的 `Get-Command` 解析、`git`、`python`、`bun`、`dotnet`、`java -version`
- 回读 HKCU/HKLM 变量清单确认删除/修正生效
- 交付时提醒：已开终端/IDE/Agent 仍是旧 PATH，需重启

## 6. 本环境实测坑

- **git-bash/MSYS 会改写路径**：`powershell -Command '... "D:\Program Files\..." ...'` 写进注册表可能变成 `D:/Program Files/...`（含空格路径更明显）。写前用 `[char]92` 构造，或写完 `Get-ItemProperty` 回读并 `.Replace("/",[string][char]92)` 修正。
- **PowerShell 5.1 读无 BOM UTF-8 中文乱码**：提权脚本保持纯 ASCII 才能稳定执行。
- **`java -version` 输出走 stderr**：PowerShell 会包成 `NativeCommandError`，但版本号仍在输出里，可 `2>&1 | Out-String` 再取。
- **`where`/`Get-Command` 命中相对路径项时假阳性**：当前工作目录在 D 盘时 `\Program Files\...` 也能解析，必须 `Test-Path` 绝对化后再判断。
- **删除 PATH 项前先确认软件是否只是"换位置"**：VS Code、JDK 这类常见工具先全盘找一下真实安装目录，避免把可用工具从 PATH 里删掉。