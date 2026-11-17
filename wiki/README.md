# 牛奶河Wiki 常用模板集 — 新装 MediaWiki 配置指南

本目录是一套零依赖的 MediaWiki 轻量模板（11 个），适配技术笔记类个人 wiki。
在新的 MediaWiki 上复刻，只需两步：**启用 ParserFunctions → 导入模板**。
本指南的每条命令均在 mc2.en（MediaWiki 1.42.3 / PHP 8.3 / SQLite）上实测通过。

## 0. 前置条件

- 官方发行版 tarball 安装的 MediaWiki（≥1.39，实测 1.42.3）——ParserFunctions 等常用扩展已 bundled 在 `extensions/` 目录，**无需下载**
- 服务器 shell 权限（root 或可 sudo）
- 确认扩展已就位：

```bash
ls $MW_HOME/extensions/ParserFunctions/   # bundled，应存在
```

> `$MW_HOME` 下文均指 wiki 安装目录（本例 `/u01/web/wiki/html`）。

## 1. 启用 ParserFunctions

模板的条件逻辑（`#if` 等）依赖此扩展。纯 PHP，零外部依赖。

```bash
cd $MW_HOME

# 1) 先备份 LocalSettings.php（带日期后缀，沿用既有习惯）
cp -p LocalSettings.php LocalSettings_$(date +%Y%m%d).php

# 2) 在最后一条 wfLoadExtension 行后追加一行
sed -i "s|wfLoadExtension( 'Popups' );|wfLoadExtension( 'Popups' );\nwfLoadExtension( 'ParserFunctions' );|" LocalSettings.php
#    ↑ 若你的 LocalSettings 没有Popups 行，手动在文件末尾加：
#    wfLoadExtension( 'ParserFunctions' );

# 3) 语法检查
php -l LocalSettings.php

# 4) 验证解析生效（输出应含 yes）
echo '{{#if:1|yes|no}}' | php maintenance/run.php parse --title 'PF测试'
```

## 2. 导入模板

### 方式 A：maintenance 脚本批量导入（推荐，本例实测）

模板源文件即本目录的 `*.wiki`（UTF-8 纯 wikitext），先整体上传到服务器：

```bash
scp -r wiki_templates/ root@<新机>:/root/wiki_tpl/
```

逐个写入（把内容经 stdin 喂给 edit 脚本，编辑归属 `--user` 指定的已有账号）：

```bash
cd $MW_HOME
for f in /root/wiki_tpl/*.wiki; do
  t=$(basename "$f" .wiki)
  sudo -u www-data php maintenance/run.php edit \
       --user Admin --summary "新增常用模板：${t}" \
       "Template:${t}" < "$f"
done
```

**⚠️ SQLite 存储的 wiki 必须用 `sudo -u www-data` 跑 maintenance**：
root 直跑会以 root 属主写 SQLite 库/journal 文件，web 端（www-data）随即写不进去，整站瘫痪。
MySQL/MariaDB 存储的 wiki 无此顾虑，可直接以运行用户或 root 跑。

### 方式 B：Web 界面手动粘贴

无 shell 时：打开 `https://<站点>/wiki/index.php/Template:<名字>`，点创建，
把对应 `*.wiki` 文件内容全文粘贴保存即可。内容与本目录文件逐字节一致。

### 导入后验证

```bash
# 模板页数量（应 = 11 + 你已有的模板数）
sqlite3 /path/to/mwbbswiki.sqlite "select count(*) from page where page_namespace=10;"

# 渲染抽检（各返回 1 即正常）
printf '{{note|测试信息}}' | sudo -u www-data php maintenance/run.php parse --title t | grep -c eef6fd   # 蓝色信息框
printf '{{warn|测试警告}}' | sudo -u www-data php maintenance/run.php parse --title t | grep -c fdf3ee   # 红色警告框
printf '{{navbox|组|[[首页]]}}' | sudo -u www-data php maintenance/run.php parse --title t | grep -c mw-collapsible
```

Web 侧：`Special:Version` 应出现 ParserFunctions；模板页（如 `Template:Note`）应能看到彩色示例框而非红链。

## 3. 模板清单

| 模板 | 用途 | 用法 |
|---|---|---|
| `{{Note}}` | 一般信息框（蓝） | `{{Note\|内容}}` 或 `{{Note\|标题\|内容}}` |
| `{{warn}}` | 警告框（红） | 同 Note |
| `{{tip}}` | 技巧框（绿） | 同 Note |
| `{{cmd}}` | 终端命令行（深色 + `$` 提示符） | `{{cmd\|systemctl restart nginx}}` |
| `{{code}}` | 浅色代码块（保留换行） | `{{code\|内容}}`；内容含 `=` 写 `{{code\|1=内容}}` |
| `{{main}}` | "本页主条目"导航（≤3 个） | `{{main\|条目名}}` |
| `{{seealso}}` | "参见"链接（≤4 个） | `{{seealso\|页面1\|页面2}}` |
| `{{navbox}}` | 可折叠导航框 | `{{navbox\|组名\|[[页面1]] · [[页面2]]}}`；传 `collapsible=`（空）则默认展开 |
| `{{stub}}` | 小作品标记 + 归类 [[:Category:小作品]] | `{{stub}}` 或 `{{stub\|说明}}` |
| `{{outdated}}` | 过时内容标记 | `{{outdated}}` 或 `{{outdated\|2025-01}}` |
| `{{version}}` | 版本徽章（小圆角胶囊） | `{{version\|适用于 1.42+}}` |

每个模板页自带 `<noinclude>` 用法文档（含参数与转义说明），在 wiki 内即可查阅。

## 4. 已知注意事项

- **模板名首字母大小写不敏感**（MediaWiki 默认）：`{{note}}` = `{{Note}}`。
- **`{{cmd}}`/`{{code}}` 的内容里**，`|`、`{{`、`}}` 会破坏模板参数，需用 `<nowiki>` 包裹或 `&#124;` 转义（模板文档页有说明）。
- **SyntaxHighlight_GeSHi 未启用**：官方虽 bundled，但需要 python/pygments 运行时。不装它则正文里的 `<syntaxhighlight>` 标签显示为纯文本（本 wiki 42 个页面如此）。若想启用，需先确认机器有 python3-pygments，再加 `wfLoadExtension( 'SyntaxHighlight_GeSHi' );`。
- **回滚**：模板导入不影响既有内容；启用扩展出问题就还原 `LocalSettings_日期.php`。
- 换新 wiki 时按需增删：源文件在本目录逐个对应模板页，改完重跑方式 A 的循环即可覆盖更新（edit.php 对已存在页面直接覆写）。
