# ReleaseLint MB

**跨平台发布文件清单检查器 · A MoonBit linter for release manifests**

当打包目录里同时有 `tools` 和 `TOOLS/index.js` 时，区分大小写的机器可以保留两者。按常见的 Windows 命名规则展开时，前者是文件，后者却要把同一个名称当作目录。即使子文件写在清单前面，ReleaseLint MB 也会指出哪两行冲突。

A case-sensitive build can ship both `tools` and `TOOLS/index.js`. A case-insensitive extractor may need the same name to be both a file and a directory. ReleaseLint MB identifies both lines, in either order. It reads a list from stdin and never opens, extracts or renames the listed paths.

[设计与验收样例 / Design and cases](DESIGN.md) · [问题清单 / Broken example](examples/problems.txt) · [修订示例 / Clean example](examples/clean.txt) · [MIT](LICENSE)

## 运行 / Run

需要 [MoonBit 工具链](https://www.moonbitlang.com/download/)及配套的标准库和 Node.js 22.13 以上版本。测试使用 `moonc v1.0.0-rc3+59b6157b9` 和 Node.js 22.19.0。无需安装其他依赖。在仓库根目录执行以下命令，生成供命令行使用的 JavaScript 模块。

Use the [MoonBit SDK](https://www.moonbitlang.com/download/) with the matching core library and Node.js 22.13 or later. The commands below need no third-party packages or package manager. Run them in the project root. The build writes generated code under `_build/`. The linter itself only consumes stdin.

```sh
moon build --target js --release --frozen -j 2
node cli.mjs --help
```

**Linux / macOS / Windows cmd.exe**

```sh
node cli.mjs < examples/clean.txt
node cli.mjs < examples/problems.txt
node cli.mjs --json < examples/problems.txt
```

**Windows PowerShell** 通过 cmd.exe 重定向原始文件字节，避免管道重新编码。Use byte-preserving redirection via cmd.exe.

```powershell
cmd.exe /d /c "node cli.mjs < examples\clean.txt"
cmd.exe /d /c "node cli.mjs --json < examples\problems.txt"
$LASTEXITCODE
```

**输入格式 / Input.** 每行一个相对文件路径。输入为 UTF-8，可有开头的 BOM。支持 LF 与 CRLF。只跳过空行，保留原行号和所有空格。目录请列出其中的文件，不要单独列目录。不能表示名称中包含换行的文件。

Supply one relative file path per line as UTF-8 with optional initial BOM and LF or CRLF line endings. Empty lines are skipped. Lines made of spaces count. List files only. Directory records and names containing embedded newlines are outside the format.

| 输入 / Input | 记录数 / Paths | 问题数 / Findings | 退出码 / Exit |
| --- | ---: | ---: | ---: |
| `examples/clean.txt` | 7 | 0 | 0 |
| `examples/problems.txt` | 12 | 9 | 1 |
| 无效 UTF-8 或选项 / Invalid UTF-8 or usage | — | — | 2 |

## 核对结果 / Read the report

问题示例中，第 2 行为空。第 3 行仍引用第 1 行。第 9 行的尾点导致它与第 13 行归一化后同名。第 5、6 行出现文件与目录冲突。建议先修改打包规则，然后用整份清单复查。下面是实际文本输出节选。

In the broken example, the empty second line keeps the next record at line 3. A trailing dot on line 9 also causes a collision with line 13. File and directory conflicts appear after other checks. Review each suggestion and run the complete list again after edits. Selected output follows.

```text
line 3 "docs/guide.md" [COLLISION] (see line 1 "docs/Guide.md")
  Different spellings share a comparison key
  Suggestion: Rename one entry with a distinct stem, such as a -v2 suffix before the extension.
line 6 "TOOLS/index.js", component 1 [FILE_PARENT] (see line 5 "tools")
  A file is also required as a directory
  Suggestion: Rename the file or use a distinct directory name, such as a -files suffix.
Paths: 12 | Findings: 9
```

`--json` 返回一个对象。用 `line` 和 `related_line` 在 `entries` 中定位两边的原文。索引从 1 开始，`component = 0` 表示整条记录。无关联行时 `related_line` 为 `null`。比较键仅供检查。

The JSON object contains `entries` with `line`, original `path` and comparison `key`, plus `findings` with `line`, `component`, nullable `related_line`, `code`, `message` and `suggestion`. Lines and components are one-based. Component zero denotes a whole record. A null key excludes structurally invalid paths from the comparison index. Never use a comparison key as a replacement path.

| 诊断 / Codes | 原因与处理 / Meaning and action |
| --- | --- |
| `ROOTED`, `DRIVE`, `EMPTY_COMPONENT`, `DOT_SEGMENT` | 使用包内相对路径，移除空分段与跳转。Use explicit, nonempty relative components. |
| `DEVICE`, `FORBIDDEN`, `TRAILING` | 替换设备保留名、非法字符、尾点或尾空格。Rename device stems, forbidden characters or trailing dots and spaces. |
| `DUPLICATE`, `COLLISION` | 重复项保留一份，同名项改用可区分的名称。Keep one copy of a repeated record or choose distinct names. |
| `FILE_PARENT` | 文件与目录改用不同的名字。Give the file and directory different names. |

## 复测 / Reproduce the checks

```sh
moon test --target wasm-gc --wasm-policy sandbox.json --frozen -j 2
moon build --target js --release --frozen -j 2
node --test test/cli.test.mjs
```

- [13 项 MoonBit 测试](lint_wbtest.mbt)验证设备名、控制字符、嵌套前缀、Unicode 边界和一份含 2,001 条记录的合成清单。The Wasm-GC tests exercise the core independently of the Node adapter.
- [19 项命令行测试](test/cli.test.mjs)直接读取设计文档的 11 组输入，逐条验证诊断与关联行，另测两份示例、错误状态和输出格式。The CLI tests assert the actual diagnostics and relationships, including an invalid UTF-8 input and terminal control characters.
- [CI](.github/workflows/ci.yml) 在 Ubuntu 上校验并安装固定版本的官方工具链，然后重复上述步骤。CI verifies both SDK and core archives before extraction. The SDK digest comes from the publisher. The core digest was calculated from the versioned official archive.

## 原理与边界 / How it works and where it stops

[MoonBit 核心](lint.mbt)保存原文，将斜杠和反斜杠都视为分隔符。逐段去掉末尾的 ASCII 空格和点，再折叠 ASCII 大小写。首轮检查每个分段并建立路径树，第二轮沿树核对每个严格父目录。这样能区分 `log` 与 `logger`，也能识别后出现的父文件。[Node.js 入口](cli.mjs)负责读入、显示和设置退出码。

MoonBit builds a component tree and checks each strict ancestor after all files are indexed. It treats both slash styles as separators, trims final ASCII spaces and dots per component and folds ASCII letters only. A spelling table distinguishes repeated lines from aliases. Node handles decoding, display and exit status.

工具按约定检查常见 Windows 风险，保留整份清单和报告在内存中。它不查询文件系统、权限、路径长度限制、短文件名、符号链接或目录大小写设置，也不做完整 Unicode 规范化。通过检查不能保证实际解压成功。

This is an in-memory portability check. Linux can treat a backslash as a literal character. Actual case handling, full Unicode equivalence, path length limits, short names, symlinks and permissions vary. A clean report cannot guarantee extraction. See [policy and references](DESIGN.md).

## 分工 / Contributions

账号持有人确定选题与核验方法，并表示已人工复核截至 2026 年 12 月 26 日北京时间 11:44 向其呈现的成果，重跑当时已有的对应测试。OpenAI Codex 经授权编写设计、实现、测试、文档及 CI 配置。上列 32 项工程测试由 Codex 在此后执行，未计为本人复测。

The account holder chose the topic and verification approach and reported reviewing the work presented by 11:44 on 26 December 2026 (UTC+8) and rerunning the tests available at that time. OpenAI Codex prepared the design, implementation, tests, documentation and CI with authorization. Codex ran the 32 project checks described above after that review.
