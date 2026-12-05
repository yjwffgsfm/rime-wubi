# 候选词调序工具

给小狼毫（Weasel / RIME）五笔方案用的一键开关，管一件事：**给候选记权重，并按组合键直接把候选上屏**。

按 `Ctrl+Shift+数字`：把当前页第 N 个候选的权重调高、同时把那个词直接上屏；下次打同一个编码，它就排在同编码最前面。
改完立刻生效，不用部署、不用重启。

功能靠 RIME 的 lua 组件实现。工具负责装载荷、挂配置、部署重启，以及把这些改动干净地撤回。

## 目录结构

```
候选词调序工具\
  候选词调序工具.cmd      菜单入口，平时就点它
  临时权重.txt            临时权重表（Ctrl+Shift+数字 自动写，也能手改）
  README.md
  DECISIONS.md            决策记录（只增不改）
  备份\
    配置备份\20261205-123145\   每次开/关前的 rime.lua、custom.yaml 和 lua 载荷
    词库备份\wubi.dict.yaml.*.bak
    载荷备份\*.bak
  工具脚本\
    weight_tool.ps1        开关本体
    common.ps1             共用函数（找 Rime、部署重启）
    apply_weights.ps1      把临时权重写回词库
    check.ps1              工程护栏自检
    payload\weight_boost.lua    lua 载荷模板
```

本机位置：`%APPDATA%\Rime\候选词调序工具\`，桌面有同名快捷方式。

## 用法

双击 `候选词调序工具.cmd`：

| 序号 | 作用 |
| --- | --- |
| `1` | 开启 |
| `2` | 关闭 |
| `3` | 查看开启状态 |
| `4` | 把临时权重写回词库 |
| `5` | 还原词库 |
| `6` | 清理备份 |
| `0` | 退出 |

每屏版式一样：上面「标题 + 分隔线」，下面几行说明。要动手的项（`1` `2` `4` `5` `6`）输入 `y` 才执行，
直接回车返回；`3` 只读，直接显示状态。执行完按任意键回菜单，换屏前都会清屏。
`6` 是二级菜单：`1` 配置备份 / `2` 词库备份 / `3` 载荷备份，`0` 回主菜单。

开启之后的按键：

| 按键 | 作用 |
| --- | --- |
| `Ctrl+Shift+1` ~ `Ctrl+Shift+9` | 把当前页第 N 个候选的权重调高，并把该候选直接上屏 |
| `Ctrl+Shift+Backspace` | 清除当前编码的全部权重改动（不上屏） |

上屏的意思是：按完组合键，那个词直接进到光标处，这次输入结束——不用再按空格或数字选。
权重照样记下来，下次打同一个编码它就排在最前。

### 权重数字怎么变

按下组合键 = 把这个候选放到第 1 名，然后按**当前显示顺序给整个编码铺满权重**：
第 1 名拿 `10 × 候选数`，往下每名少 10，最后一名拿 10。

`ggtt` 有三个候选，按一次 `Ctrl+Shift+1` 就写成：

```
ggtt   五笔      30
ggtt   来来往往  20
ggtt   开玩笑    10
```

三条一次写全，所以写回词库时「谁是 20、谁是 10」没有歧义。候选数由过滤器在出候选时数出来
（去重后的真实数量），不是照词库估的。

- 按到的候选已经在第 1 名、且表里已经写全 → 只上屏，不改表；
- 表里条目数比候选数少（比如刚换了方案）→ 按新顺序整表重写，补齐所有候选。

数字只在同一个编码内部比大小，绝对数值没有额外含义。

## 开启后到底改了哪些文件

都在**你的 RIME 用户目录**里（本机是 `%APPDATA%\Rime`），不碰小狼毫安装目录。

| 文件 | 改法 | 关闭时 |
| --- | --- | --- |
| `<用户目录>\lua\weight_boost.lua` | 新增，从 `工具脚本\payload\` 复制 | 删除 |
| `<用户目录>\rime.lua` | 末尾追加一个标记块，`require` 模块并挂出全局名 | 整块删除 |
| `<用户目录>\wubi.custom.yaml` | 追加一个标记块：`engine/filters/+` 挂权重过滤器，`engine/processors` 把权重处理器插到 `selector` 前面 | 整块删除 |
| `<用户目录>\wubi.dict.yaml` | 只有点「4 写回词库」时才改第三列，改前备份 `.bak` | 不回滚（用菜单 `5` 还原） |
| 输入法进程 | 装完配置后部署并重启 `WeaselServer.exe` | 同样部署 + 重启 |

`rime.lua` 里追加的块长这样：

```lua
-- >>> wubi_tool BEGIN（本工具自动写入，勿手改）
local _ok_wb, _wb = pcall(require, "weight_boost")
if _ok_wb then
	weight_boost = _wb
	weight_boost_filter = _wb.filter
	weight_boost_processor = _wb.processor
end
-- <<< wubi_tool END
```

`wubi.custom.yaml` 里追加的块长这样（processors 是从你的方案文件里读出来、按原顺序重写的，
只多了一行 `lua_processor@weight_boost_processor`）：

```yaml
# >>> wubi_tool BEGIN（本工具自动写入，勿手改；关闭工具即整块删除）
  # 候选权重：Ctrl+Shift+1~9 抬权重并上屏，Ctrl+Shift+Backspace 清除；规则见 <用户目录>/候选词调序工具/README.md
  engine/filters/+:
    - lua_filter@weight_boost_filter
  engine/processors:
    - ascii_composer
    ...
    - lua_processor@weight_boost_processor
    - selector
    ...
# <<< wubi_tool END
```

关闭只撤这些挂载，**不动数据**：`临时权重.txt` 留着，下次开启继续用。
如果机器上还留着早期「候选调序」的 `lua\pin_order.lua` 和 `pin_order.txt`，
关闭时会把它们清掉（`pin_order.txt` 先另存一份到 `备份\载荷备份\`）。

## 数据文件

`临时权重.txt`，格式 `编码<TAB>词<TAB>权重`，同一编码里权重大的排前面：

```
ggtt	五笔	30
ggtt	开玩笑	20
ggtt	来来往往	10
```

- 删掉某个编码的全部行 = 该编码恢复词库原序（也可以按 `Ctrl+Shift+Backspace`）；
- 列之间是 **Tab**，不是空格；文件用 UTF-8 保存即可；
- 手工改完不用重启，下一次输入就按新表排。

## 备份与还原

- `备份\配置备份\<时间戳>\`：每次开/关前，把 `rime.lua`、`wubi.custom.yaml`、lua 载荷各存一份；
- `备份\词库备份\`：菜单 `4` 写词库前的 `wubi.dict.yaml.*.bak`；
- `备份\载荷备份\`：历史版本 lua、旧调序数据。

菜单 `5` 用 `备份\词库备份\` 里最近的一份覆盖当前词库（会丢掉那之后的权重改动）；
菜单 `6` 清理这三类备份：先选分类、确认，执行时会把要删的清单列出来，只删文件夹里的内容，
三个分类文件夹本身保留。

## 自检与决策记录

- `powershell -File 工具脚本\check.ps1`：护栏自检，查 `.ps1` 的 UTF-8 BOM、`.cmd` 的 GBK+CRLF、
  lua 块配平、叙述词回潮，并跑一次 `status` 冒烟；退出码非 0 表示有项没过。
- `DECISIONS.md`：每个「为什么这样定」的决策一条，只增不改。
- `pin_order` 兼容清理只保留到 0.2.0（见 DECISIONS 0004），之后连兼容代码一起删。

## 换一台电脑

1. 对方装好小狼毫（0.17.x，自带 lua 支持）；
2. 把整个 `候选词调序工具` 文件夹拷过去任意位置（桌面、D 盘都行），名字也可以改；
3. 双击 `候选词调序工具.cmd` → `1`。

工具自己找位置：

- **用户目录**：读注册表 `HKCU\Software\Rime\Weasel\RimeUserDir`，没有就退回 `%APPDATA%\Rime`。
  用户名不同、用户目录在 D 盘，都跟着走；
- **小狼毫安装目录**：先看正在跑的 `WeaselServer.exe`，再扫各固定盘的 `Program Files\Rime`、`Rime`，
  最后查卸载表里 `小狼毫|Weasel` 的路径；
- **方案**：默认 `wubi`，对方方案名不一样就 `weight_tool.ps1 on -Schema 他的方案名`。

数据位置固定是 `<用户目录>\<本文件夹名>\临时权重.txt`。装载荷时工具会把这两个中文名字
换算成 GBK 字节转义写进 lua（librime-lua 的 `io.open` 只认 ANSI 路径，直接写中文会打不开）。

## 需要注意的地方

- **改了文件夹名，要重新点一次 `1`**。lua 里记的是「用户目录 / 当前文件夹名 / 临时权重.txt」，
  改名后旧路径就失效了；重装一次会自动跟上。
- **别把 `临时权重.txt` 挪走**，它必须和工具文件夹在一起，且工具文件夹必须在用户目录下那一层。
- **部署期间会卡一下**，十几秒，期间打字可能没反应，属于正常；重启 `WeaselServer` 的瞬间同样会短暂打不出字。
- **`候选词调序工具.cmd` 是 GBK 编码**。用记事本改它时要另存为 ANSI，存成 UTF-8 中文会变乱码。
- **`wubi.custom.yaml` 里那块是自动写的**，手动改会被下次开启覆盖；要改配置请改块外面。
- `Alt+数字` 会被 Windows 当系统快捷键吞掉，`Ctrl+数字` 留给 RIME 自己的选字，所以权重用 `Ctrl+Shift+数字`。
- 只在小狼毫 0.17.4 上验证过。版本差别大时 `engine/processors` 的键名可能不同，需要调 `工具脚本\weight_tool.ps1`。
- 命令行也能用：`powershell -File 工具脚本\weight_tool.ps1 on|off|status|apply|restore|clean [-Kind 1|2|3] [-Schema wubi] [-Force] [-NoDeploy]`，
  `-NoDeploy` 只改文件不部署，适合排查问题。
- 如果开启后一个字都打不出来：先看 `WeaselServer.exe` 在不在，再检查 `<用户目录>\rime.lua` 里的标记块
  是不是以 `--` 开头（`#` 在 Lua 里不是注释，写了会让整份文件失效）。
