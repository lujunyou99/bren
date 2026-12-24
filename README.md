# bren

`bren` 是一个用 C 写的、简短优雅的批量重命名工具，核心场景是把一批文件的某个后缀改成另一个后缀。

名字来自 **b**atch **ren**ame。它只做一件事：同目录改名，不碰文件内容，不引入配置文件，不隐藏默认行为。

## 安装

```sh
gcc -O2 -Wall -Wextra -o bren bren.c
sudo install -m 0755 bren /usr/local/bin/bren
```

不引入外部依赖，POSIX 环境即可编译运行。

## 用法

```
bren [选项] <旧后缀> <新后缀> [目录...]
```

后缀必须显式传入，且必须以 `.` 开头：

```sh
bren .txt .md
bren -r .txt .md ~/arch-notes
find . -name '*.txt' -print0 | bren --null .txt .md
```

省略目录时处理当前目录。旧后缀与新后缀必须不同，否则报用法错误。

## 选项

| 选项 | 说明 |
|---|---|
| `-r`, `--recursive` | 递归子目录，默认只处理当前层 |
| `-n`, `--dry-run` | 干跑，打印计划的目标路径，不改名 |
| `-v`, `--verbose` | 打印每个实际改名 |
| `-L`, `--follow-link` | 处理符号链接本身，默认跳过 |
| `-f`, `--force` | 目标存在时覆盖，默认自动编号 |
| `-i`, `--ignore-case` | 匹配旧后缀时忽略大小写，新后缀保持用户传入的大小写 |
| `-a`, `--hidden` | 处理隐藏文件与隐藏目录，默认跳过 |
| `-0`, `--print0` | 输出记录以 NUL 结尾，而非换行 |
| `--interactive` | 配合 `-f`，覆盖前提示；拒绝后该目标保留到本批结束 |
| `--stdin` | 从 stdin 读换行分隔的文件路径 |
| `--null` | 从 stdin 读 NUL 分隔的文件路径，配合 `find -print0` |
| `-h`, `--help` | 显示帮助 |
| `--version` | 显示版本 |

## 行为说明

- **只改扩展名**，不修改目录部分，不跨文件系统。
- **默认不覆盖**。目标已存在时自动编号：`a.txt -> a.md`，若 `a.md` 已存在则 `a-1.md`、`a-2.md`……取第一个不存在的名字。
- **默认不递归**，`-r` 才递归。递归时不跟随符号链接目录，避免循环。
- **默认跳过符号链接**，`-L` 才处理链接本身。
- **默认跳过隐藏文件**，目录遍历和管道模式一致，`-a` 才处理。
- **固定字节序排序**，不受 `LC_COLLATE` 影响，保证编号和输出可预测。
- **批内目标名预留**：同一批里多个文件竞争同一目标名时，后续文件自动编号，不会互相覆盖。干跑与真实执行的规划一致。
- **源等于目标时跳过**：`bren -i .TXT .txt` 遇到 `a.txt` 不会把它改名成 `a-1.txt`。
- **默认静默**，像 `mv` 一样。错误信息走 stderr，正常计划与结果走 stdout。
- **单个文件失败继续处理**，最后返回非零退出码。
- **默认可预测、非交互**。交互只通过显式 `--interactive` 开启。
- **`--interactive` 只在 `-f` 要覆盖已存在目标时提示**。自动编号不提示，干跑不提示。
- **`--interactive` 拒绝覆盖后，该目标在本批剩余部分保持预留**，后续竞争文件自动编号到 `a-1.md` 等，不再重复提示。
- **`--interactive` 不能与 `--stdin` / `--null` 同用**，因为提示需要从 stdin 读回答。

## 退出码

| 退出码 | 含义 |
|---|---|
| 0 | 全部成功 |
| 1 | 至少有一个文件失败 |
| 2 | 用法错误 |

## 示例

```sh
# 当前目录 .txt 改 .md
bren .txt .md

# 递归，干跑看计划
bren -rn .txt .md ~/notes

# 目标已存在时覆盖
bren -f .txt .md

# 覆盖前确认
bren -f --interactive .txt .md

# 大小写不敏感匹配，新后缀保持 .Md
bren -i .TXT .Md

# 处理隐藏文件
bren -a .txt .md

# 配合 find，处理含空格和换行的文件名
find . -name '*.txt' -print0 | bren --null .txt .md

# 干跑输出 NUL 分隔，供下游工具消费
bren -n -0 .txt .md | xargs -0 ...
```

## 设计原则

- 显式优于隐式：后缀必须传，覆盖必须 `-f`，隐藏必须 `-a`。
- 可预测优于方便：固定字节序，批内预留，干跑与执行一致。
- 可组合优于交互：错误走 stderr，正常输出走 stdout，`-0` 供管道消费。
- 简单优于通用：只做后缀批量改名，不做正则、不做内容转换、不做配置文件。

## 测试

仓库包含 7 个 POSIX sh 测试脚本：

```sh
gcc -O2 -Wall -Wextra -o bren bren.c
for t in test_parse.sh test_target.sh test_rename.sh test_walk.sh \
         test_reserve.sh test_stdin.sh test_interactive.sh; do
    printf '=== %s ===\n' "$t"
    sh "$t" ./bren || echo "FAILED: $t"
done
```

## 许可

MIT
