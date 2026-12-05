# 豆包任务管家 · Doubao Task Warden

[![Download](https://img.shields.io/badge/%E2%AC%87%EF%B8%8F%20%E4%B8%8B%E8%BD%BD%E6%9C%80%E6%96%B0%E7%89%88-macOS%20arm64-2ea44f?style=for-the-badge)](../../releases/latest)
[![License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)

> **没经过严谨测试，请谨慎使用。**
>
> 这是个自己用着顺手才拿出来的东西，作者只在 macOS 26 + Apple 芯片这一种环境上跑过，没做兼容性测试、没做边界测试，也没有开发者签名。它可以只看不改（不代替你发消息），但它依赖非公开的豆包 CLI 输出格式，豆包一升级，它可能就是坏的。
>
> **这个仓库更主要的作用是把源代码放出来**：下载、改、升级、拿去学，都随意。用得不对、想加功能，自己动手比等更新快。Issues 里说一声我看到会回，但不承诺修。

一个 macOS 菜单栏小工具，把豆包（Doubao）里同时进行的多个会话盯住：谁还在生成、谁已经出了结果但你没点开、哪个是两小时前丢下的，一眼看完，点一下直接跳回那条对话。

> 场景很具体：讲课时一边开着豆包干三四件事，有的在项目里、有的是临时起的、有的在置顶，讲完就找不着了。

![菜单栏面板](docs/popover.png)

## 它解决什么

- **不用再翻侧边栏**：所有会话（项目内 / 临时 / 置顶）汇总成一个列表，按「有待看的」排前面。
- **区分三种状态**：`生成中`（还在出字）、`待查看`（有结果落到列表里，你没点开）、`已处理`。
- **有新结果会提醒**：右上角浮出卡片，点一下直接进那条对话，不打断你正在讲的课。
- **点一行就跳过去**：走豆包自己的深链 `doubaoapp://chat/<会话ID>`，直接在客户端打开对应会话。

![任务看板](docs/dashboard.png)

## 工作原理

数据全部来自豆包官方 CLI，不抓屏、不注入、不碰客户端内部：

```bash
doubao --list --limit 80 --json     # 会话列表（标题、更新时间、工作目录）
doubao --export <session_id>        # 单条会话历史，用来算「第几轮」和「上次问了什么」
```

程序每 10 秒（可调）跑一次列表，对有变化的会话按需浅取历史。已读 / 置顶 / 静音这类状态 CLI 不返回，由本工具在本地维护：

```
~/Library/Application Support/DoubaoTaskWarden/state.json
```

## 安装

### 方式一：下载现成的 App（推荐）

1. 到 [Releases](../../releases/latest) 下载 `DoubaoTaskWarden-1.0.0-macOS-arm64.zip`，解压后把 `豆包任务管家.app` 拖进「应用程序」。
2. 因为没做 Apple 开发者签名，第一次打开会被 Gatekeeper 拦。解除隔离：

   ```bash
   xattr -dr com.apple.quarantine "/Applications/豆包任务管家.app"
   open "/Applications/豆包任务管家.app"
   ```

3. 菜单栏出现一个「叠层 + 数字」的图标，数字是待查看条数。

> 现成包只含 Apple Silicon（arm64）版本，系统要求 macOS 13+。

### 方式二：从源码编译

需要 Xcode Command Line Tools（`xcode-select --install`），不需要完整 Xcode 工程。

```bash
git clone https://github.com/lichangzhangVibeCoding/doubao-task-warden.git
cd doubao-task-warden
./build.sh      # 产物在 build/豆包任务管家.app
./install.sh    # 编译 + 装到 /Applications + 启动
```

## 前置条件：装好并登录豆包 CLI

这是唯一的数据来源，必须先打通：

```bash
npm install -g '@bytedance/doubao-cli' --registry=https://registry.npmjs.org/
doubao login                  # 手机扫码
doubao auth status --verify   # 应返回「登录成功」
doubao --list --limit 3       # 能看到会话标题就通了
```

CLI 掉登录时，面板顶部会出现橙色提示条，右键菜单点「在终端登录」扫码即可。

## 怎么用

| 操作 | 结果 |
| --- | --- |
| 点菜单栏图标 / 右上角浮动入口 / Dock 图标 | 打开面板与看板 |
| 点面板里任意一行 | 跳到豆包客户端里这条对话，同时标记已处理 |
| 悬停一行 | 出现三个小按钮：标记已处理 / 置顶 / 静音 |
| 右键一行 | 在豆包打开、复制会话 ID、在终端继续（`doubao --resume <id>`） |
| 点提醒卡片 | 直接进触发这条提醒的会话 |
| 右键菜单栏图标 | 打开看板 / 立即刷新 / 暂停监控 / 终端登录 / 开机自启 / 设置 / 退出 |

看板窗口适合讲课前扫一眼，按 `待查看 / 生成中 / 已处理` 筛选，也能搜索标题或项目名。

默认只显示「最近一小时内活跃过」的会话，讲一整天的课不会漏；要翻更早的，勾上「显示更早的会话」。

## 入口在哪（三个都有）

启动后有三个入口，随便用一个：

- **菜单栏图标**：一个叠层小图标，右边带待查看条数。
- **右上角浮动胶囊**：显示「任务 N」，点一下开看板，右键出菜单，可以拖到别处。只在系统没给菜单栏分配位置时才自动出现。
- **Dock 图标**：常驻，点开就是看板。不想要可以在设置里关掉。

![右上角浮动入口](docs/entry.png)

每次启动都会直接把看板摊开，不用找图标。

## 想在菜单栏里调界面：开发模式

macOS 26 会藏 `.app` 的菜单栏图标，但**同一份代码不带外壳运行就正常**。调图标、数字、点击、面板样式时用这个：

```bash
./tools/dev-menubar.sh           # 真实会话
./tools/dev-menubar.sh --demo    # 演示数据
```

它把源码编成一个裸可执行文件（`build/dev-menubar`），菜单栏图标会正常出现在右侧图标区，点开就是面板，点任意一条照样跳到豆包对应会话。脚本会先停掉正在跑的 `.app` 版，避免两个实例抢同一个 state.json。

这个形态没有 Dock 图标、没有 URL scheme，退出在菜单里选「退出」。日常讲课用 `./build.sh` 出的看板版就够。

## 桌面快捷启动（可选）

想在桌面留一个双击就能用的图标：

```bash
./tools/make-desktop-launcher.sh
```

生成的是「启动豆包任务管家-开发版」，双击拉起的是开发形态（`build/dev-menubar`，菜单栏图标能正常显示）。源码改过它会自动重编，已在跑时只提示一声，不会起第二个；起之前会先停掉 `.app` 版，避免两个实例抢同一份 `state.json`。

## 提醒长什么样

![提醒卡片](docs/notification.png)

没有开发者签名证书时，macOS 不允许向通知中心发消息，所以默认用应用内自绘浮窗（右上角滑出、7 秒自动收、点一下进对应会话）。日后用开发者证书重签，会自动改走系统通知中心。

豆包窗口在最前面时不会弹，避免打断你正在看的会话；同时 10 秒内最多一条。

## 可调项

设置面板里可以改：

- 轮询间隔（默认 10 秒）
- 是否提醒、是否带提示音
- 豆包在前台时是否自动把会话标为已处理
- 是否深度取会话历史（关掉更省资源，但拿不到「第几轮 / 上次问了什么」）
- 自定义 CLI 路径（默认依次找 `/opt/homebrew/bin/doubao`、`/usr/local/bin/doubao`、`~/.local/bin/doubao`）
- 开机自启

## 已知边界

- **只读**：不代替你发消息，只观察和跳转。
- **已读是本地推断**：CLI 不返回 `pinned` / `unread`，「已处理」依据是「你有没有点开过 + 豆包是否在前台」。
- **跳转会在客户端新开标签页**，这是豆包自己的行为，连点几条会攒几个标签。
- **CLI 未登录 / 未安装**时列表为空，面板顶部会给出提示。
- **macOS 26 会藏本机编译 App 的菜单栏图标**：系统把状态项塞到屏幕角落的 (0, -22) 或时钟底下，肉眼看不见（同一份代码不带 .app 外壳就正常，是系统的分配策略，不是代码问题）。所以加了右上角浮动胶囊兜底，也把 Dock 图标打开了。
- 目前构建产物是 arm64；Intel Mac 需要把 `build.sh` 里的 `-target` 改成 `x86_64-apple-macos13.0`（或做 universal 合并）。

## 目录结构

```
Sources/
  Models.swift     数据模型、状态机枚举、设置项
  CLI.swift        调用 doubao CLI、解析 JSON（含日志行剥离）
  Monitor.swift    轮询、状态归并、提醒节流、本地状态持久化
  Views.swift      面板 / 看板 / 设置界面
  App.swift        菜单栏、弹窗、右键菜单、窗口管理
  AppMain.swift    入口与调试参数
  Notifier.swift   系统通知 / 自绘浮窗 / 深链跳转
  Snapshot.swift   离屏截图（调试用）
Resources/AppIcon.icns
build.sh           编译 + 组 bundle + ad-hoc 签名
install.sh         编译 + 安装到 /Applications
docs/              截图
```

调试参数：`--demo`（假数据展示）、`--notify-test`（弹一条测试提醒）、`--frame <path>` / `--pframe <path>`（输出窗口坐标，配合 `screencapture -R` 自检）。

## 找作者

李厂长，软件公司创始人，团队从 300 人压到 30 人，全流程用 VibeCoding 干活。做企业 AI 转型、私有云智能体，也带人学怎么用 AI 写东西。

- 视频号：**李厂长说AI**
- 抖音：**李厂长说AI**
- 微信：**weblee**
- GitHub：[@lichangzhangVibeCoding](https://github.com/lichangzhangVibeCoding)

工具用得不对劲、想加功能、想拿去改，都欢迎来聊。

## 许可

MIT License，见 [LICENSE](LICENSE)。

本工具与字节跳动无关，只是调用了公开的豆包 CLI。