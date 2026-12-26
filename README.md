# ReleaseLint MB

**发布前，先用文件清单查出可能在 Windows 上撞名的路径。**

ReleaseLint MB 计划用 MoonBit 检查打包清单。开发者可以在 Linux 上生成清单，把它交给检查器，再根据原始行号调整文件名或打包规则。检查器只读取输入的文本，不会遍历目录、解压文件或修改磁盘。

当前处于第一阶段，交付范围为设计、验收样例及 MIT 许可证。本版没有可执行程序或测试通过记录。

## 一个容易漏掉的冲突

下面的清单包含三个文件，中间有一个空行。

```text
docs/Guide.md

docs/guide.md
assets/NUL.txt
```

预期报告应指出第 1、3 行在采用 ASCII 大小写不敏感的目标环境中可能指向同一个文件。第 4 行使用了 Windows 设备保留名，添加扩展名仍有问题。可考虑把第 3 行改为 `docs/guide-quickstart.md`，把第 4 行改为 `assets/null-example.txt`。建议由维护者复核，程序不会代为改名。

在通常区分大小写的 Linux 目录中，前两条记录可以分别存在。Windows 目录也可能配置为区分大小写。报告采用明确的可移植性规则，无法从清单得知目标磁盘的实际设置。参见 [Microsoft 对文件名大小写的说明](https://learn.microsoft.com/en-us/windows/wsl/case-sensitivity)。

## 实现计划

1. MoonBit 核心接收每行一个文件相对路径的文本，保留原始记录和从 1 开始的行号。先做单条路径检查，再关联重复项、归一化同名项和文件与目录冲突。
2. 用 [设计与验收样例](DESIGN.md) 核对诊断、原始行号和建议，覆盖正常输入、反向排列和多个问题共存的情况。
3. Node.js 入口只负责读取标准输入，并按选项把文本或 JSON 写到标准输出。两种格式应来自同一份 MoonBit 检查结果。

## 分工与许可

账号持有人确认选题，并负责后续复核规则、运行结果及发布内容。OpenAI Codex 受授权起草设计和文档，后续将编写实现与测试。实际验证和提交状态会在完成后单独记录。项目使用 [MIT 许可证](LICENSE)。

## English summary

ReleaseLint MB is a planned MoonBit linter for newline-delimited lists of relative file paths. It will retain the original records and line numbers, flag Windows naming hazards and identify duplicate, colliding or conflicting file paths. A small Node.js adapter will handle stdin and text or JSON output. No directory scan or rename is planned.

This milestone contains the design, acceptance examples and license. The account holder confirmed the topic and will review the implementation, checks and release. OpenAI Codex drafted the design and documentation and will prepare the code and tests. This milestone does not include an executable.
