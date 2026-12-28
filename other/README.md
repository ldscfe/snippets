# other

不适合归入其他分类的独立小工具。

## md-browser.html

单文件 Markdown 文档浏览器，用 Chrome 或 Edge 直接打开。

### 功能

- 点击左侧「增加目录」，选择一个或多个本地目录，浏览其中的 `.md` 文件。
- 支持目录树折叠、按文件名或路径搜索、YAML front-matter 元数据展示、代码高亮。
- 文档中的图片链接（如 `[标题](https://.../image.jpg)`、`images.openai.com`、Google favicons 等）会自动内联显示为图片卡片；加载失败时回退为原文字链接。
- 图片卡片提供「保存到 MD」按钮：首次保存时按浏览器提示授予该文件的编辑权限，工具会把原文中的 `[文本](URL)` 改写为 `![文本](URL)` 并写回原 `.md` 文件，其余内容、front-matter 与换行风格保持不变。

### 说明

- 图片仍引用远程 URL，不会把图片二进制嵌入 MD 文件；离线查看需保证图片 URL 可访问。
- 保存需要浏览器支持 File System Access API（最新版 Chrome 或 Edge），并通过 `localhost` 或 HTTPS 打开页面。
- 页面依赖 CDN 加载 marked、DOMPurify、js-yaml 与 highlight.js，首次打开需要网络连接。
