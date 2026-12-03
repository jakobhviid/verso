# How Verso speaks Chinese (Simplified)

Simplified Chinese as people in mainland China read it about technology: the words they see in their iPhone, their Mac
and their Linux desktop. The glossary (`../glossary.md`) lists the terms in English; the Chinese for each is in
"Terms", below, until the glossary has a column for it. This guide has the rest, and the reason for each choice where
the sources disagree. The catalog is `po/zh_CN.po` (gettext's `zh_CN`); Apple's tables call the language `zh-Hans`.

**Status:** `po/zh_CN.po` is translated in full, made by a model following this guide and the glossary; no speaker of
Chinese has read it yet.

The sources, in order of weight:
- **Apple's Simplified Chinese**, which most people with an iPhone or a Mac in China read every day: Photos, Finder and
  Settings on iOS 27 and macOS, searched at [applelocalization.com](https://applelocalization.com) (an unofficial index
  of the systems' own string tables): 图库, 相簿, 共享相簿, 最近删除, 已隐藏, 媒体类型, 精选集, 个人收藏, 智能相簿,
  实况照片, 调整位置, 调整日期与时间, 访达, 边栏, 菜单栏, 系统设置, 钥匙串, 快捷指令, 小组件, 实时活动, 主屏幕,
  低数据模式, 减弱动态效果, 快速查看, 进一步了解, 立即备份.
- **GNOME's Simplified Chinese**, made by the [zh_CN team](https://l10n.gnome.org/teams/zh_CN/): the `po/zh_CN.po` of
  nautilus, gnome-shell and gnome-control-center on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME): 文件, 顶栏,
  侧边栏, 首选项, 回收站, 挂载, 卸载, 密钥环, 应用, and mnemonics written `首选项(_P)`.
- **Immich's Simplified Chinese**,
  [`i18n/zh_Hans.json`](https://github.com/immich-app/immich/blob/main/i18n/zh_Hans.json), which the server's own web
  app shows: its terms are used where they are good ("Where Verso differs from Immich", below): 时间线, 锁定文件夹,
  归档, 堆叠, 取消堆叠, 重复项, 释放空间, API 密钥, 探索, 实用工具, 标签.

## The voice

- **"你"**, never "您", as Apple's Simplified Chinese addresses people ("你的 iPhone", "你要删除…吗？"). Immich's
  Chinese mixes the two; Verso does not.
- **Short and plain,** as the English is: what happened, and what to do. "请" only where a sentence asks the person to
  do something next ("请重新登录"), never as decoration; no "抱歉", no "哎呀".
- **No exclamation marks.**
- **Active, and Verso as the subject** where the English has it: "Verso 会在顶栏中显示其图标". The passive with 被 is
  kept for where the English stresses what happens to a thing ("此视频将被永久删除"); otherwise a topic sentence
  needs none ("相簿已删除").
- **A question asks,** as Apple's do, with the full-width question mark: "删除相簿？", "移到回收站？".
- **Verso never says "I".** A switch the English words as the person's own sentence ("Tell me when a new version is
  out") keeps the person's "我" ("有新版本时通知我"), as Apple's Chinese does; Verso speaks of itself by name.

## Words: the loanword rule

Use the Chinese word the platforms use; Chinese takes few English words into technology, and those it takes are
names and abbreviations. Where Apple and GNOME differ, the word Apple uses wins for what the person sees on an Apple
device and in texts shared by every platform, and GNOME's for what names a GNOME place; but one word serves both where
two would leave the same interface saying the same thing two ways.

Kept in Latin letters: names (Verso, Immich, iCloud, iPhone, GNOME, Flatpak, AppImage, Homebrew), abbreviations
(API, PIN, URL, GPS, HDR, SDR, OCR, MCP, SSO, ZIP, UTC, SHA-256, AI), units (MB, GB, GiB, px, fps) and the drive's
English folder names.

Chinese words, one each for every platform:

| English | Chinese | Why |
|---|---|---|
| app | 应用 | GNOME, and everyday Chinese. Apple writes "App"; Verso uses 应用 on every platform so that a text shared by Linux and the Mac and one shown on the Mac alone say it the same way. Apple's own place names keep theirs ("“设置”>“App”>“照片”") |
| copy | 复制 | GNOME and everyday Chinese. Apple's Mac writes 拷贝; one word for every platform, as for app |
| save | 保存 | GNOME and everyday Chinese; Apple's 存储 is kept only where it names the Mac's own Save dialog ("打开”和“存储”对话框") |
| click; tap | 点击; 轻点 | 点击 on Linux and the Mac, 轻点 on the iPhone, the iPad and the TV, as Apple's iOS writes it |
| rename | 重命名 | GNOME, and shorter than Apple's 重新命名 |
| reset | 重置 | Apple and GNOME |
| sidebar | 边栏 | Apple; 侧边栏 is kept for the sidebar of GNOME's Files, as GNOME names it |
| download, upload | 下载, 上传 | Everyone |
| delete, remove | 删除, 移除 | Apple's Photos: 删除 destroys, 移除 takes out of a place |
| share | 共享 | Apple ("共享相簿", "共享…"); Immich's 分享 is not used |
| folder | 文件夹 | Everyone |
| settings, preferences | 设置; 首选项 | Apple's Settings and Verso's Settings window on Apple; GNOME's Preferences, Verso's window on Linux, keeps GNOME's word |
| back up, backup | 备份 | Apple ("立即备份"), Immich |
| thumbnail, preview | 缩略图, 预览图 | Apple, GNOME and Immich |
| keychain; keyring | 钥匙串; 密钥环 | Apple; GNOME |
| notification | 通知 | Apple and GNOME |
| item | 项目 | Apple's Photos ("删除项目"), counted with 个 |
| password | 密码 | Everyone |
| account | 账户 | Apple and Immich |
| sign in, sign out | 登录, 退出登录 | Apple; 登录 is also the noun, the sign-in |
| permission | 权限 | Everyone; the same word wherever a permission is meant |
| AI agent | AI 智能体 | The current Chinese for an agent; "代理" reads as a network proxy, which Verso also mentions |

**Photo is 照片, picture is 图片 or 图像.** A photo in the library is a 照片, counted 张; a picture that is not a
library photo (an account's picture, the app icon's design) is 图片, and the picture copied to the clipboard is 图像,
as "复制图像" in Apple's and GNOME's menus.

**Original is 原片,** Apple's Photos' word ("下载并保留原片"); a file's original form, where the English means the file
rather than the photo, is 原始文件.

**A photo's place is 位置 or 地点:** Location (where a photo was taken, its coordinates) is 位置, as Apple's
"调整位置"; Place and Places (a named city or country) are 地点, as Apple's and Immich's "地点".

**A few more words,** settled while translating:
- **Lens is 镜头,** a camera's and the one drawn on the app icon alike.
- **The Date Scroller is 日期滚动条,** the strip of years and months dragged to move through the timeline; never
  时间线, which is the Timeline itself.
- **Trust a certificate is 信任,** and a trusted one is 受信任的 ("信任此证书", "受信任的证书").
- **Like is 赞** for the button and the noun ("赞", "取消赞", "{count} 个赞", "{names} 赞了"), as people say it of
  comments and likes; Apple's 喜欢 is a music app's.
- **Delete Forever is 彻底删除, Delete Permanently 永久删除:** two English texts, two Chinese ones.
- **"This cannot be undone" is always 此操作无法撤销。**, and "This can't be undone" the same.
- **Status lines read as ongoing:** "正在上传…", "正在检查…", "正在等待 Immich"; a finished state is 已 and a
  participle ("已上传", "已暂停"). Never the imperative for a status.
- **The system's own names** where a text points to them: 低数据模式 (Low Data Mode), 减弱动态效果 (Reduce Motion),
  蜂窝网络 (Cellular), 无线局域网 (Wi-Fi), 浏览 (Files' Browse), 隐私与安全性 (Privacy & Security), Apple 地图 (Apple
  Maps), 快速查看 (Quick Look), 聚焦搜索 (Spotlight), 程序坞 (Dock), 启动台 (Launchpad), 隔空播放 (AirPlay), 面容 ID
  and 触控 ID (Face ID, Touch ID), 实况照片 (Live Photo); Finder's sidebar has 个人收藏, 桌面, 文稿 and 位置, and the
  Mac's Downloads folder is 下载.

## The platforms' names

A text that names a place in the system uses that platform's own Chinese name, so a person finds it. The comment for
translators says on which platform a text shows. An app's name used as a place goes in quotation marks where it is an
ordinary word too ("在“文件”中打开", "从“照片”导入"), as Apple writes them; 访达 needs none.

| The place | Apple | GNOME |
|---|---|---|
| The file manager | 访达 (Mac), “文件” (iPhone, iPad) | “文件” |
| The bar at the top | 菜单栏 | 顶栏 |
| A window's sidebar | 边栏 | 侧边栏 |
| The system's settings | 系统设置 (Mac), 设置 (iPhone, iPad) | 设置 |
| Apps in the shell | 程序坞 | 应用网格, 程序坞 |

A path through the settings is written as Apple writes it, each step in quotation marks and joined by >:
"“系统设置”>“通用”>“登录项与扩展”>“文件提供程序”". Where the English has an arrow, it stays.

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, Immich Gallery, and Apple's and
GNOME's names that their Chinese keeps (iCloud, iPhone, iPad, Mac, Apple TV, TestFlight, App Store, GNOME, Flatpak).
Chinese has no endings: a name takes 的 for the genitive ("Verso 的设置", "Immich 的回收站"). "The drive" in a
sentence is 驱动器.

**The drive's folder names stay English** (`../glossary.md`), after or before a word that says what they are:
"显示 People 分区", "Upload 文件夹", "复制到 Upload 的文件夹".

**Names Apple's Chinese translates are translated:** Live Photo is 实况照片, Face ID 面容 ID, Touch ID 触控 ID, the
Dock 程序坞, AirPlay 隔空播放, as Apple's Simplified Chinese writes them. Top Shelf stays English (see the open
questions, below).

## Capitals

Chinese has none. English title case and sentence case make no difference; a Latin name keeps its own capitals, and an
abbreviation stays in capitals ("API 密钥", "PIN 码"). The Apple TV's LIVE and OFF badges become 实况 and 关闭.

## Punctuation

- **Full-width punctuation** in Chinese text: ，。：；？！（）、. A sentence ends in 。; a heading, button or menu item
  has none, as in the English. Parentheses are full width ("（{error}）", "（HTTP {status}）"), and half width, with
  a space before, only around a technical token that stands alone after a sentence ("(asset.delete)", "(0600)").
- **Quotation marks: “…”,** as Apple's and GNOME's Simplified Chinese write them ("删除“{name}”？"), never straight
  quotes or 「」. A page, a button or a menu item named in a sentence takes them: "在“显示选项”中选择“所有项目”".
- **The ellipsis** is the one character `…`, straight after the word, as Apple's Chinese writes it ("导出…"). GNOME
  writes "……" in some catalogs; Verso keeps the single character, as the English has it.
- **The enumeration comma 、** joins items of a list ("照片、相簿、人物和地点"); "和" before the last.
- **No dashes for a pause** (AGENTS.md has no em-dashes, and Chinese's double dash, the 破折号, is left out with them): a colon, a comma,
  parentheses or two sentences.
- **Spacing:** a space between Chinese and Latin letters or digits, as Apple's Simplified Chinese writes it ("8 个字符",
  "Immich 服务器", "API 密钥"); none next to full-width punctuation ("删除“{name}”？"), and none inside a written-out date
  ("2018年11月17日"). A placeholder takes the same spaces as the value it holds: "{count} 张照片", "{host} 的证书";
  a placeholder that holds Chinese or a date sits without spaces ("{list}和{last}", "{year}年{month}").

## Verbs

- **Buttons and menu items are the bare verb phrase:** 删除, 共享, 下载, 复制链接, 添加到相簿, 移到回收站, as on
  both platforms. A heading that asks is the phrase with a question mark: "删除相簿？".
- **A status is ongoing or done:** 正在… for what goes on ("正在导入第 {done} 个，共 {total} 个"), 已… for what is
  done ("已导入", "已暂停"); a toast after an action is the 已 form ("已将 {count} 个项目添加到相簿").
- **"Cannot" is 无法:** "无法载入照片", "无法连接到 {host}".
- **Turn On, Turn Off** are 打开 and 关闭, as Apple's Chinese writes a switch; a switch's state is 已打开 or 已关闭,
  and the short value beside a setting is 开 or 关.
- **Done** is 完成, **Undo** 撤销, **Cancel** 取消, **Try Again** and **Retry** 重试, **Learn More** 进一步了解.

## Numbers, dates and units

- **Numbers** come formatted from the system where a value fills a placeholder; Chinese writes Western digits.
- **A unit** follows the number after a space: `12 MB`, `1024 px`; a percentage has none (`30%`).
- **Counts take a measure word:** 张 for photos, 个 for videos, items, albums, folders, groups and files, 位 or 人 for
  people, 台 for devices, 条 for comments and notifications.
- **Dates and times** come from the system's formatters in the person's language. Linux builds a date from parts, which
  the Chinese orders as Chinese writes it: "{year}年{month}{day}日", "{year}年{month}" for a month,
  "{year}年{month}{day}日 {weekday}" with the weekday after, and a range "{year}年{month}{first_day}日至{last_day}日".
  {month} holds the month's name as the system writes it in Chinese ("11月").
- **Times** are the 24-hour clock, from the system.

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English, and as many times as the English has it;
  `po/i18n.py check` fails when one is dropped. Never translate the name inside the braces.
- **Move them** where Chinese word order wants them, which is often: the time and place go before the verb ("{date}
  {time} 过期"), the thing owned before 的 ("{app} 的设置"), the count before its measure word.
- **No gender, no case, no endings:** a placeholder never changes form. Where a value is a name that may be ordinary
  words (an album's, a tag's), it goes in quotation marks: "已添加到“{album}”".
- **A list filled in** (`{abilities}`, `{list}`) joins without spaces: "访问者可以{abilities}".

## Plurals

Chinese has one form (`nplurals=1; plural=0;`, Unicode CLDR's `other`): a plural entry gets one translation, written
for any count, with the count and its measure word ("{count} 张照片", "{count} 个项目"). A sentence whose English
changes with the count ("it" or "them") is written once, with a word that fits any number ("它们", or the noun again).
Where the English drops the count in the singular, the Chinese keeps it.

## Length

Chinese runs shorter than English in characters, though each is wider; a button, a menu item, a tab and a switch's
title have no more room than the English uses.
- Drop words a title does not need: "删除相簿？", not "你要删除这个相簿吗？".
- Prefer the platforms' short forms: 完成 for Done, 进一步了解 for Learn More, 简介 for the Mac's Get Info.
- Descriptions and messages may run longer, but a line in a notification or the top bar's menu stays one line.

## Mnemonics

GTK's texts mark a key with `_` before a letter (`_Edit Sidebar`, `_Cancel`), which Alt and the letter press. As
GNOME's Chinese writes it, the translation keeps exactly one mnemonic, the Latin letter in parentheses after the
words, before an ellipsis: "编辑边栏(_E)", "首选项(_P)", "解锁(_U)…", "欢迎使用 Verso(_W)…". The letter is the
English's, so people who know the English keys find them; within one menu no two items share a letter. The English
main menu gives `New _Album…` and `_About Verso` both A; the Chinese makes About `关于 Verso(_B)`. Apple's texts have
no mnemonics, and a `_` in a text that has none in English is not added.

## Where Verso differs from Immich

Immich's Chinese is the server's, and many of its terms are Verso's too (时间线, 锁定文件夹, 归档, 堆叠, 取消堆叠,
重复项, 释放空间, API 密钥, 探索, 实用工具, 标签, 人物, 地点). It differs where Immich's Chinese is inconsistent or
another word is the one people see on their devices:
- **相簿, not 相册,** for an album: Apple's Photos ("共享相簿", "新建相簿", "智能相簿"). The desktop entry's search
  keywords carry both, so a search for 相册 finds Verso.
- **图库, not 资源库,** for the library: Apple's Photos ("图库" is Photos' first tab).
- **回忆, not 那年今日,** for memories: Apple's word, and one that serves "a memory" as well as the page; Immich's
  那年今日 reads as the page's name only.
- **个人收藏, not 收藏夹,** for the Favorites page, as Apple's Photos; the verb is 收藏, and 取消收藏.
- **伙伴共享 and 伙伴, not 好友共享 and 协作者:** Immich's Chinese names Partner Sharing and a partner two ways;
  伙伴 is one word for both, and is not 好友 (a friend on a social network).
- **共享, not 分享,** for share: Apple.
- **内容 for the search by what photos show (照片内容 on Linux):** Immich's 以文搜图 describes the technique, not what
  is searched; Linux's English is "What Photos Show" for the same reason.
- **项目 for an item,** never 资源 (Immich's word for an asset, which the interface never shows).
- **Immich 网页版** for Immich's web app, as Chinese names a service's web version.

## Open questions for a speaker

- **Top Shelf** stays English; tvOS's Simplified Chinese name for it was not found in the sources.
- **The dash** on GNOME is 程序坞 here, as Ubuntu's Chinese names its dock; GNOME's own catalogs were not checked for
  it.
- **App or 应用:** Verso writes 应用 everywhere; a speaker on a Mac may prefer Apple's "App" in Apple-only texts.
- **复制 or 拷贝, 保存 or 存储:** the same question for Apple's Mac words.

## Terms

The Chinese for each term of `../glossary.md`, in the form a sentence needs.

**Names never translated:** Verso, Verso for Immich, Verso Drive (驱动器 for "the drive"), Verso Dev, Verso Gallery,
Immich (Immich 服务器, Immich 链接), Immich Mount, Immich Drive, Immich Crosslink, iCloud, Finder as 访达, Apple TV,
TestFlight, App Store, GNOME, Flatpak; Live Photo, Face ID, Touch ID and the Dock as Apple's Chinese writes them
(实况照片, 面容 ID, 触控 ID, 程序坞).

**The drive's folders:** Photos, Albums, People, Places, Favorites, Archive, Upload, beside a word that says what they
are: "显示 People 分区", "Upload 文件夹".

| English | zh_CN |
|---|---|
| Library | 图库 |
| Timeline | 时间线 |
| Photo | 照片 (张) |
| Video | 视频 (个) |
| Item | 项目 (个) |
| Asset | Not used: 照片, 视频 or 项目 |
| Picture | 图片 |
| Album | 相簿 |
| Shared Album | 共享相簿 |
| Shared Link | 共享链接 |
| Partner Sharing, Partner | 伙伴共享; 伙伴 |
| People, Person | 人物; 人物 |
| Places, Place | 地点; 地点 |
| Map | 地图 |
| Memories, Memory | 回忆; 回忆 |
| Tags, Tag | 标签; 标签 |
| Folders | 文件夹 |
| Archive (the page) | 归档 |
| Archive, Unarchive (the actions) | 归档; 取消归档 |
| Favorites, Favorite | 个人收藏; 收藏 (the verb), 已收藏; 添加到个人收藏, 从个人收藏中移除 |
| Locked Folder | 锁定文件夹 |
| PIN code | PIN 码 |
| Trash (Linux) | 回收站; 移到回收站; 清空回收站 |
| Recently Deleted (Apple) | 最近删除 (in “” in a sentence) |
| Restore | 恢复 |
| Delete Permanently | 永久删除 |
| Upload | 上传 |
| Back Up, Backup | 备份; 立即备份 |
| Free Up Space | 释放空间 |
| Stack, Unstack, Remove from Stack | 堆叠; 取消堆叠; 从堆叠中移除 |
| Duplicates | 重复项 |
| Smart Search | 智能搜索 |
| Smart Album | 智能相簿 |
| Context (Mac), What Photos Show (Linux) | 内容; 照片内容 |
| File Name | 文件名 |
| Description | 描述 |
| Text in Images, Text in Photos | 图像中的文字; 照片中的文字 |
| Location | 位置; 调整位置 |
| Date and Time | 日期与时间; 调整日期与时间 |
| External Library | 外部图库 |
| Server | 服务器 |
| API Key | API 密钥 |
| Sign In, Sign Out | 登录; 退出登录 |
| Sign-in | 登录 |
| Account | 账户 |
| Password | 密码 |
| User | 用户 |
| Administration | 管理; 管理员 |
| Explore | 探索 |
| Utilities (Linux) | 实用工具 |
| Photos (the app) | “照片” |
| Library, Collections, Albums (Photos' tabs) | 图库, 精选集, 相簿 |
| Hidden | 已隐藏 |
| Media Types | 媒体类型 |
| Finder | 访达 (在访达中显示) |
| Files (GNOME) | “文件” (在“文件”中打开) |
| Files (iPhone, iPad) | “文件” (“文件”应用) |
| Menu bar | 菜单栏 |
| Top bar | 顶栏 |
| Sidebar | 边栏; 侧边栏 for GNOME's Files |
| Settings (the system's) | 设置 |
| System Settings | 系统设置 |
| Settings, Preferences (Verso's) | 设置 (Apple); 首选项 (Linux) |
| Shortcuts | 快捷指令 |
| Keyboard Shortcuts | 键盘快捷键 |
| Widget | 小组件 |
| Live Activity | 实时活动 |
| Home Screen, Lock Screen | 主屏幕; 锁屏 |
| Top Shelf | Top Shelf |
| Keychain, keyring | 钥匙串; 密钥环 |
| Notification | 通知 |
| App | 应用 |
| App grid, dash | 应用网格; 程序坞 |
| Browser | 浏览器 |
| Web app | 网页版 (Immich 网页版) |
| Thumbnail | 缩略图 |
| Preview | 预览图 |
| Original | 原片 |
| Cache | 缓存 |
| Mount, Unmount | 挂载; 卸载 |
| Share | 共享 |
| Copy Link | 复制链接 |
| Copy Immich Link | 复制 Immich 链接 |
| Open in Immich | 在 Immich 中打开 |
| Show in {app} | 在 {app} 中显示 |
| Download | 下载 |
| Delete | 删除 |
| Remove | 移除 |
| Remove from Album | 从相簿中移除 |
| Add to Album | 添加到相簿 |
| New Album | 新建相簿 |
| Select, Select All | 选择; 全选 |
| Zoom In, Zoom Out | 放大; 缩小 |
| Edit | 编辑 |
| Rename | 重命名 |
| Cancel | 取消 |
| Done | 完成 |
| Undo | 撤销 |
| Open, Close | 打开; 关闭 |
| Quit {app} | 退出 {app} |
| Check for Updates | 检查更新 |
| Turn On, Turn Off | 打开; 关闭 |
| Try Again | 重试 |
| Learn More | 进一步了解 |
