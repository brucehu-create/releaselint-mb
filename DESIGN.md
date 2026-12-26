# ReleaseLint MB 设计与验收 / Design and acceptance

本文记录第一阶段约定的行为。命令行测试直接读取第 4 节表格中的输入，逐条核对行号、诊断类型与关联行。

The CLI tests read the original acceptance examples in section 4 and check each diagnostic code, source line and related line.

## 1. 输入边界 / Input boundary

输入是已解码的文本，每行表示一个文件的相对路径。LF 与 CRLF 都作为换行符。去掉换行符后仍保留原文，包括前后空格。行号从 1 开始，只跳过长度为 0 的行，后续行号不重排。全是空格的记录仍须检查。文件名中的换行无法用本格式表达。

清单本身是唯一依据。工具不会访问清单列出的路径、解析符号链接、推测未知编码或判断文件是否实际存在。无法可靠解码时，入口应报告输入错误，避免用替换字符生成新的比较键。

Each decoded line represents one relative file path. Strip the LF or CRLF terminator only. Preserve the original text and one-based line number, including gaps left by empty lines. Whitespace-only records are significant. The tool will neither infer unknown encodings nor inspect the filesystem. Embedded line breaks cannot be represented.

## 2. MoonBit 核心 / MoonBit core

| 检查 / Check | 行为 / Behavior |
|---|---|
| 路径结构 / Structure | 按 `/` 和 `\` 切分。标出根路径、盘符路径、UNC 路径、空分段、`.` 和 `..` 分段。不会自动消解上级路径。 / Split on either separator. Flag rooted, drive-qualified or UNC paths, empty components and dot segments. Never resolve parent references. |
| 分段名称 / Names | 逐段检查尾部的 ASCII 空格或点、控制字符及 Windows 文件名不允许的符号，如 `?`、`*`、`:`。 / Check each component for trailing ASCII spaces or dots, control characters and disallowed Windows filename characters. |
| 设备名 / Devices | 按 ASCII 大小写不敏感方式检查首个点之前的名称，覆盖 `CON`、`PRN`、`AUX`、`NUL`、`COM1` 至 `COM9` 和 `LPT1` 至 `LPT9`。目录段同样检查。 / Check device stems in every component, including names with one or more extensions. |
| 比较键 / Comparison | 对可比较的分段去掉尾部 ASCII 空格和点，仅折叠 ASCII 字母大小写，再用统一分隔符连接。原文保持不变。 / Trim trailing ASCII spaces and dots per component, fold ASCII case and unify separators in a separate key. |
| 同名 / Identity | 原文相同归为重复。不同原文对应同一比较键时，报告归一化同名。 / Distinguish exact duplicates from distinct spellings that share a key. |
| 文件与目录 / File and directory | 一个完整文件键是另一条记录的严格分段前缀时报告冲突。先列子文件或先列父文件都应检出。 / Detect proper component prefixes in either order. A shared string prefix alone is insufficient. |

逐行记录路径和单行问题，按完整比较键建立分段前缀树。全部记录建索引后，逐个检查每条路径的严格父目录。绝对路径或遍历分段不会被悄悄改写成合法相对路径。若同时存在段尾问题与同名冲突，报告应能呈现两种原因。

Collect the records and local diagnostics before looking up complete keys and their component prefixes. Keep both the naming warning and a resulting collision visible. A suggestion can propose a new spelling or ask the maintainer to correct the manifest. It must never trigger a filesystem write.

## 3. 报告与进程状态 / Output and exit status

Node.js 仅读取标准输入、选择文本或 JSON 序列化、写标准输出并设置退出状态。规则判断留在 MoonBit。报告应包含原始路径、行号、问题原因和可操作的建议。涉及多条记录时应列出关联行。文本显示可用引号或转义标明尾部空格，JSON 应能还原原文。建议改名后要重新检查整份清单。

Node.js handles stdin, text or JSON output and process status. MoonBit supplies the same findings for both renderers. Include original records, line numbers, related lines, reasons and suggested actions. Recheck the whole list after making a change.

| 状态 / Exit | 含义 / Meaning |
|---|---|
| 0 | 清单未命中已定义规则 / No findings under the selected rules |
| 1 | 发现路径问题 / One or more findings |
| 2 | 用法或输入错误 / Usage or input error |

## 4. 验收样例 / Acceptance cases

每行表格是独立样例。下方 JSON 数组仅用来无歧义地表示各行。复测时将数组元素按原顺序用换行连接后写入标准输入。不要把数组本身作为输入。

Each row stands alone. Decode the array and join its strings with newlines before passing the text to stdin. The JSON array is test notation only.

| # | 各行原文 / Lines | 预期诊断 / Expected finding | Exit |
|---|---|---|---|
| 1 | `["docs/readme.md","docs2/readme.md",".env.example"]` | 通过，目录前缀不同 / Distinct directories and a valid dotfile | 0 |
| 2 | `["a.txt","","a.txt"]` | 第 1、3 行完全重复 / Exact duplicate on lines 1 and 3 | 1 |
| 3 | `["Docs/Intro.md","docs\\intro.md"]` | 两行归一化同名 / Same key after separator and ASCII case folding | 1 |
| 4 | `["data/a","data/a. "]` | 第 2 行段尾异常，并与第 1 行同名 / Trailing dot and space plus a collision | 1 |
| 5 | `["img/NuL.tar.gz","COM2/map.svg"]` | 两行均含设备保留名 / Device names in a file and a directory | 1 |
| 6 | `["img/part?.svg","img/a:b.svg"]` | 两行均有非法字符 / Both records contain forbidden characters | 1 |
| 7 | `["/bin/app","C:\\out\\app","../app","x//app","x/./app"]` | 逐行标出根路径、盘符、上级引用、空段及当前目录段 / Flag each invalid path structure | 1 |
| 8 | `["tools","TOOLS/index.js"]` | 文件又被用作目录 / File used as a parent directory | 1 |
| 9 | `["TOOLS/index.js","tools"]` | 反向排列仍能关联两行 / Same conflict in reverse order | 1 |
| 10 | `["log","logger/info.txt","COM10.txt"]` | 通过，字符串前缀与完整分段不同 / No component conflict or reserved device | 0 |
| 11 | `["","   ",""]` | 只报告第 2 行 / Only the whitespace-only line is invalid | 1 |

另测同一份清单分别使用 LF 和 CRLF，应得到相同的原始记录与行号。把完全相同的清单分别交给文本和 JSON 输出模式，应得到同一组问题。传入不支持的选项应返回 2。

Repeat with LF and CRLF, compare text and JSON findings, and expect exit 2 for an unsupported option.

## 5. 关联规则 / Linking policy

没有合法层次结构的记录使用空比较键（`null`）。去掉开头的根标记或盘符后仍检查余下的名称，段号从 1 重新开始。设备名或含非法字符的非空分段仍可参与比较，便于在一次运行中看见复合问题。比较键不能作为修复后的路径使用。

Exact duplicates point to the first occurrence of that spelling. Each new spelling sharing a comparison key points to its first occurrence under that key. The second pass follows the component tree and reports each strict ancestor file, citing its first line. This avoids comparing every pair of paths. Findings from this pass follow the first-pass findings. Root markers and drive prefixes are excluded from component numbering. A rejected structure yields a null key but name checks still run.

## 6. 平台范围 / Platform scope

此规则面向需要在常见 Windows 环境中展开的文件清单。Linux 路径以 `/` 分段，反斜杠可作为普通字符，常见文件系统也可区分大小写。按上述策略报告的冲突未必会在 Linux 上发生。工具仅采用约定的 ASCII 比较规则，不模拟完整的 Unicode 规范化、文件系统别名或每个操作系统的路径解析行为。检查通过无法保证在所有目标机器上成功解压。

The target is a Windows-oriented portability check. Linux can distinguish names that this policy groups together. ASCII-only comparison leaves out full Unicode equivalence, filesystem aliases and machine-specific behavior. A clean report cannot guarantee extraction on every target.

规则依据 / References

- [Microsoft Learn — Windows naming conventions](https://learn.microsoft.com/en-us/windows/win32/fileio/naming-a-file#naming-conventions)
- [Microsoft Learn — Case sensitivity](https://learn.microsoft.com/en-us/windows/wsl/case-sensitivity)
- [Linux manual — pathname(7)](https://man7.org/linux/man-pages/man7/pathname.7.html)
