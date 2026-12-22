# GitDownloader

GitDownloader 是一个纯下载器。
内置 GitHub 下载加速代理（4 个节点下拉选择）、自定义加速代理，以及下载网络代理（HTTP/SOCKS5）。

## 特点

* 单窗口：下载地址、下载路径、下载网络代理、加速代理选项、进度显示都在同一个窗口里
* **拖放地址识别**：把下载地址拖放到窗口上，自动识别并填入"下载地址"输入框；拖入本地文件会提示只支持下载地址；**下载进行中不接受新的拖拽地址**（提示等待完成或暂停）
* 下载地址输入框：填写任意 http/https 下载地址
* 下载路径输入框：固定的下载文件夹（默认为 `GitDownloader.exe` 所在目录），文件名从下载地址自动推导；右侧"浏览"按钮可打开文件夹选择对话框，选中后立即保存配置
* 下载网络代理：可勾选"下载网络代理"并填写代理地址（HTTP 或 SOCKS5，如 `http://127.0.0.1:7890`、`socks5://127.0.0.1:1080`），下载的所有连接（探测、单连接、分段）都走该代理；不勾选则直连。与加速代理相互独立，可同时使用
* 加速下载：可勾选"使用内置加速代理"并在下拉框中选择 1 个内置的 GitHub 下载加速代理（gh-proxy.com 提供的 4 个节点）改写 GitHub 下载链接，加快下载速度，失败时回退直连；也可勾选"自定义加速代理"填写自己的地址。两个选项相互独立：只勾内置用下拉框选中的那个，只勾自定义只用自定义的，都勾则自定义的优先。仅加速 GitHub 下载
* 分段并行下载：大文件（默认超过 10 MB）自动分成多段（默认 4 段）并行下载，速度更快；服务器不支持 Range 或文件较小时自动用单连接
* 断点续传：分段下载失败或暂停后，重试时自动从断点继续；程序重启后，在下载文件夹中发现未完成的分段下载（进度文件 `<文件名>.gitdownloader`）时，用相同的下载地址点"开始"即从断点继续；单连接下载（小文件）不支持续传，暂停后从头下载
* 失败自动重试（默认 2 次）
* 实时下载进度和速度（如 `45 %  ·  3.2 MB/s`），进度条 + 百分比
* 暂停 / 继续
* "打开文件夹"按钮始终可用，下载进行中也可用（未设置下载路径时打开 `GitDownloader.exe` 所在目录）
* "打开文件"按钮：下载完成后显示，用系统默认程序打开刚下载的文件；输入或拖入新的下载地址时自动隐藏并禁用
* 下载完成后显示"下载完成"，设置区域恢复可编辑、按钮变回"开始"，可直接下载下一个文件；窗口通过标题栏关闭
* 网络层使用内嵌的 libcurl（随 exe 打包，运行时释放到临时目录），无需安装 curl 或任何第三方组件
* 中文/英文内置，按系统界面语言自动选择（`--lang=en` / `--lang=zh` 可强制）
* 应用图标：exe 文件与所有窗口使用 `gitdownloader.ico`（编译时嵌入 exe，运行时从 exe 加载）
* 日志文件 `gitdownloader.log`

## 目录结构

```
GitDownloader/
  README.md
  build.ps1                 ; 构建脚本（清理 build/、编译、输出 GitDownloader.exe）
  gitdownloader.ico         ; 应用图标（源文件）
  trunk/win32/
    GitDownloader.au3       ; 入口脚本（全局变量、Main）
    gitdownloader.ico       ; 应用图标（编译时由 build.ps1 嵌入 exe）
    include/                ; 按功能拆分的模块
      lang.au3              ; 语言检测与翻译
      log.au3               ; 日志、错误提示、退出
      helpers.au3           ; 路径/URL 辅助函数
      config.au3            ; 配置读写（gitdownloader.ini）
      net.au3               ; 网络层（libcurl：下载、分段下载与断点续传、HEAD 探测）
      accel.au3             ; 加速下载链接（内置 GitHub 下载加速代理、自定义加速代理）
      download.au3          ; 下载窗口、拖放识别与下载执行
    lib/                    ; 内嵌的第三方组件（编译时打包进 exe，运行时释放到 %TEMP%）
      libcurl-x64.dll       ; 网络层（libcurl）
      LICENSE-curl.txt
```

## 快速开始

1. 编译 `trunk/win32/GitDownloader.au3`，得到 `GitDownloader.exe`。
2. 运行 `GitDownloader.exe`。
3. 填写**下载地址**（或把地址拖放到窗口上），确认**下载路径**（默认为 exe 所在目录，可点"浏览"选择其他文件夹）。
4. 可选：勾选"下载网络代理"填写代理地址，和/或勾选"下载加速代理"（内置节点下拉选择）和/或"自定义下载加速代理"。
5. 点"开始"下载。下载中可点"暂停"，暂停后点"开始"继续；下载中也可点"打开文件夹"查看下载目录。
6. 下载完成后点"打开文件"直接打开刚下载的文件，或点"打开文件夹"查看文件；点"关闭"退出。

## 拖放地址识别

* 把下载地址（http/https 开头的文本）拖放到窗口任意位置 → 自动填入"下载地址"输入框，并显示推导出的文件名。
* 支持从浏览器直接拖拽链接（基于 OLE 拖放），也支持从资源管理器拖入文本。
* 拖入的文本中只要包含 http/https 地址即可识别（前后文字会被忽略）。
* 拖入本地文件 → 提示"本程序只支持下载地址"。

## 配置

配置文件为 `GitDownloader.exe` 同目录下的 `gitdownloader.ini`，首次启动时自动创建（写入默认值，下载路径初始化为 exe 所在目录），点"开始"或通过"浏览"选择下载文件夹时自动保存。

### `[Internet]`

| 键 | 默认值 | 说明 |
| --- | --- | --- |
| `DownloadPath` | exe 所在目录 | 下载存储文件夹；首次启动时写入 exe 所在目录；留空也表示 exe 所在目录 |
| `UserAgent` | `GitDownloader/1.0` | 下载请求的 User-Agent |
| `DownloadRetries` | `2` | 下载失败后的重试次数（总尝试次数 = 重试次数 + 1） |
| `DownloadSegments` | `4` | 分段并行下载的分段数；`1` = 禁用分段（单连接下载） |
| `SegmentThreshold` | `10485760` | 小于此字节数（默认 10 MB）的文件不分段，始终单连接下载 |
| `DownloadProxyEnabled` | `no` | `yes`：下载走网络代理（窗口勾选"下载网络代理"）；`no`：直连 |
| `DownloadProxyServer` | 空 | 下载网络代理地址；协议由 scheme 决定：`http://127.0.0.1:7890`、`socks5://127.0.0.1:1080`、`socks5h://127.0.0.1:1080`（socks5h 由代理解析域名）；裸 `host:port` 按 HTTP 处理 |
| `DownloadAccelEnabled` | `no` | `yes`：用内置加速代理改写 GitHub 下载链接（加快下载速度）；`no`：直接下载 |
| `DownloadAccelSelected` | `https://gh-proxy.org/` | 勾选 `DownloadAccelEnabled` 时使用的内置加速代理，必须是 4 个内置地址之一；其他值回退到默认地址 |
| `DownloadAccelCustom` | 空 | 自定义加速代理地址（格式同内置的，如 `https://gh.example.com/`）；勾选"自定义加速代理"（`DownloadAccelCustomEnabled=yes`）时使用 |
| `DownloadAccelCustomEnabled` | `no` | `yes`：使用自定义加速代理（与 `DownloadAccelEnabled` 相互独立；两者都勾选时自定义的优先尝试）；`no`：不使用自定义的 |

### 加速下载原理

* 勾选加速选项后，GitHub 的下载链接会被改写为 `加速代理地址 + 原始链接`，例如 `https://gh-proxy.org/https://github.com/owner/repo/releases/download/v1/file.zip`。
* "使用内置加速代理"和"自定义加速代理"是两个相互独立的选项：只勾选内置的，用下拉框中选中的那个；只勾选自定义的，只用自定义的；都勾选，自定义的优先尝试。
* 内置的 4 个加速代理（`gh-proxy.org`、`v4.gh-proxy.org`、`v6.gh-proxy.org`、`cdn.gh-proxy.org`）来自 [gh-proxy.com](https://gh-proxy.com/)，固定不可修改。
* 只加速 GitHub 的下载链接；其他网站的地址直接下载。
* 加速代理失败时回退到原始链接直连。

### 下载网络代理原理

* 网络代理与加速代理是两回事，不冲突，可同时生效：**网络代理决定"怎么连"**（连接走代理服务器），**加速代理决定"从哪个地址下"**（只改写下载链接）。加速代理只改写链接，连接本身仍使用配置的网络代理。
* 勾选"下载网络代理"并填写地址后，下载的所有连接都走该代理：Range 探测（HEAD）、单连接下载、分段下载的每一段。不勾选则直连。
* 协议由地址的 scheme 决定：

| 地址示例 | 说明 | 常见软件 |
| --- | --- | --- |
| `http://127.0.0.1:7890` | HTTP 代理；HTTPS 用 `CONNECT` 隧道 | Clash 7890（mixed）、v2rayN 10809 |
| `socks5://127.0.0.1:1080` | SOCKS5；本机解析域名 | 同上 |
| `socks5h://127.0.0.1:1080` | SOCKS5；由代理解析域名（避免本机 DNS 污染） | 同上 |
| `127.0.0.1:7890`（裸地址） | 按 HTTP 代理处理 | 同上 |

* 需要用户名/密码认证的 SOCKS5 代理暂不支持。

## 编译

需要安装 [AutoIt v3](https://www.autoitscript.com/site/autoit/)：

```powershell
.\build.ps1
```

生成的 `GitDownloader.exe` 输出到 `build/` 目录。

> 源码包含中文，必须保存为 **UTF-8 with BOM**。

## 注意事项

* GitDownloader **只下载**：不解压、不安装、不启动任何程序，下载的文件原样保留在下载文件夹。
* 文件名从下载地址的最后一个路径段自动推导（去掉查询参数）；如需改名，下载完成后自行重命名。
* 下载中断（暂停、关闭、崩溃）后，分段下载的进度保存在下载文件夹的进度文件 `<文件名>.gitdownloader` 中；重新启动后，用相同的下载地址点"开始"即从断点恢复（下载地址或分段数变化时进度文件作废，从头下载）。单连接下载（小文件）无进度文件，暂停后从头下载。
* 网络层使用 libcurl 8.23.0（x64），编译时内嵌进 exe，首次运行时释放到 `%TEMP%\GitDownloader_libcurl_8.23.0.dll`；`exe` 同目录的 `lib\libcurl-x64.dll` 优先使用。curl 的许可证见 `trunk/win32/lib/LICENSE-curl.txt`。
* 界面语言根据 Windows 显示语言自动选择，没有外部翻译文件。
* 中文源码必须保存为 UTF-8 with BOM。