# How Verso speaks Japanese

Japanese as Japanese people read it about technology: the words they see in their iPhone, their Mac and their
desktop, katakana loanwords among them where Japanese uses them. The glossary (`../glossary.md`) lists the terms in
English; the Japanese for each is in "Terms", below, until the glossary has a Japanese column. This guide has the rest,
and the reason for each choice where the sources disagree.

**Status:** `po/ja.po` is translated in full, made by a model following this guide and the glossary; no Japanese
speaker has read it yet.

The sources, in order of weight:
- **Apple's Japanese**, which most Japanese people with an iPhone or a Mac read every day: Photos (写真), Finder and
  Settings (設定) on iOS 27 and macOS, searched at [applelocalization.com](https://applelocalization.com) (an
  unofficial index of the systems' own string tables): "最近削除した項目", "非表示", "共有アルバム", "メモリー",
  "位置情報を調整", "日付と時刻を調整", "新規スマートアルバム", "ライブアクティビティ", "ホーム画面", "詳しい情報",
  "今すぐバックアップを作成", "情報を見る", "Finderで表示", "システム設定".
- **GNOME's Japanese**, made by [GNOME's Japanese team](https://l10n.gnome.org/teams/ja/): the `po/ja.po` of nautilus
  and gnome-shell on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME): "ファイル", "ゴミ箱", "マウント",
  "アンマウント", "サイドバー", "トップバー", and the mnemonic written after the word, "開く(_O)".
- **Immich's Japanese**, [`i18n/ja.json`](https://github.com/immich-app/immich/blob/main/i18n/ja.json), which the
  server's own web app shows: its terms are used where they are good ("Where Verso differs from Immich", below).
- **The JTF style guide** ([日本翻訳連盟 JTF日本語標準スタイルガイド](https://www.jtf.jp/tips/styleguide)), for
  punctuation and spacing where the platforms do not settle them.

## The voice

- **です/ます in sentences,** as Apple's Japanese writes every message, footer and question: "この操作は取り消せません。",
  "サーバに接続できません。". A question asks with ますか: "アルバムを削除しますか？".
- **Plain noun phrases for buttons, menu items, titles and switches,** as Apple's and GNOME's do: "削除", "アルバムに追加",
  "リンクをコピー", "Verso Driveをオンにする". No です/ます in them, and no polite request (ください) on a button.
- **A request in a message** ends in ください: "もう一度サインインしてください。". No "恐れ入りますが" or "申し訳ありません".
- **"あなた"** only where the English needs a person named ("あなたと共有"); most sentences leave the subject out, as
  Japanese does. **Verso never says "I"** (私): Verso speaks of itself by name, "Versoは…".
- **No exclamation marks.**

## Words: the loanword rule

Use the word Japanese people see about technology, which is often a katakana loanword. The test is what Apple's,
GNOME's or Immich's Japanese shows, and where they differ, the word most people see (Apple's) or the shorter one.

**The long vowel at a word's end follows Apple:** サーバ, フォルダ, ユーザ, コンピュータ, ブラウザ, ファイルマネージャ,
パスワードマネージャ, フィルタ, ビューア, as Apple's Japanese writes them (JIS Z 8301's rule for words of three or more
morae). Words Apple writes with the mark keep it: メモリー, ギャラリー, カバー. Immich's and Microsoft's Japanese write
サーバー and フォルダー; one catalog serves every platform, so Verso follows the one most of its readers see on their
devices.

Katakana where Japanese uses the loanword:

| Word | Japanese | Why |
|---|---|---|
| album, library, timeline | アルバム, ライブラリ, タイムライン | Apple, Immich |
| download, upload, backup | ダウンロード, アップロード, バックアップ | Everyone |
| link, tag, stack | リンク, タグ, スタック | Apple ("リンクをコピー"), Immich |
| widget, Live Activity | ウィジェット, ライブアクティビティ | Apple |
| thumbnail, preview, original | サムネイル, プレビュー, オリジナル | GNOME and Immich write サムネイル; Apple's older サムネール is not used |
| cache, server, API key | キャッシュ, サーバ, APIキー | Everyone |
| sign in, sign out | サインイン, サインアウト | Apple ("サインイン", "サインアウト…"); Immich's ログイン is the web's word |
| app | アプリ | Apple ("最近削除したアプリ"), GNOME |

Kanji where Japanese uses the native word:

| English | Japanese | Why |
|---|---|---|
| photo, video | 写真, ビデオ | Apple's Photos ("写真", "ビデオ"); Immich's 動画 is not used |
| item | 項目 | Apple ("最近削除した項目", "^0項目") |
| delete, share, select | 削除, 共有, 選択 | Apple's Photos |
| remove | 取り除く | Apple ("ホーム画面から取り除く"), keeping it apart from 削除 |
| settings | 設定 | Apple and GNOME, for Settings and Preferences alike |
| location, place | 位置情報, 場所 | Apple ("位置情報を調整", Places is "場所") |
| memories | メモリー | Apple's Photos ("メモリー"); Immich's 思い出 is not used |
| people (the page), person | ピープル, 人物 | Apple ("ピープルとペット") for the page; 人物 for a person, as Immich |
| notification | 通知 | Everyone |
| undo, try again | 取り消す, やり直す | Apple ("取り消す", "やり直す") |
| restore | 復元 | Apple's Photos, Immich |
| merge | 結合 | Apple ("重複項目を結合") |

**A few more words,** settled while translating:
- **The Date Scroller is "日付スクロールバー",** the strip of years along the grid's edge, not タイムライン (the photos).
- **Locked Folder is "ロックされたフォルダ",** as Apple names the locked Hidden and Recently Deleted albums; Immich's
  鍵付きフォルダー reads as a product name of its own.
- **Lens is "レンズ",** Paper "ペーパー", Day and Night "昼" and "夜", Graphite "グラファイト" (Apple's accent colour), the
  icon's designs in katakana (ミスト, サンド, ダーク, フレーム, スレート, スカイ).
- **Delete Forever is "永久に削除",** Delete Permanently "完全に削除": two English texts, two Japanese ones.
- **"This cannot be undone." is always "この操作は取り消せません。"**
- **Keep (a memory) is "保持",** Kept "保持中", as for a status.
- **Rating (a photo's stars) is "評価",** "評価なし" for No Rating: the everyday word; レート is a rate.
- **Permissions** are "権限", **access** "アクセス権", in every text.
- **The system's own names** where a text points to them: 省データモード (Low Data Mode), 視差効果を減らす (Reduce Motion),
  モバイル通信 (Cellular), ブラウズ (Files' Browse), プライバシーとセキュリティ, Appleマップ, クイックルック (Quick Look),
  フルアクセス, iCloud写真, iCloud共有写真ライブラリ; Finder's sidebar: よく使う項目, デスクトップ, 書類, 場所.

## The platforms' names

A text that names a place in the system uses that platform's own Japanese name, so a person finds it.

| The place | Apple | GNOME |
|---|---|---|
| The file manager | Finder (Mac), 「ファイル」App (iPhone, iPad) | 「ファイル」 |
| The bar at the top | メニューバー | トップバー |
| A window's sidebar | サイドバー | サイドバー |
| The system's settings | システム設定 (Mac), 「設定」 (iPhone, iPad) | 設定 |
| Apps in the shell | Dock | アプリグリッド, Dash |

An app whose name is a common word is quoted when a sentence names it: 「ファイル」で開く, 「写真」に保存, as Apple writes
"“ファイル”App" (Verso uses 「」 for its quotes, below).

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, and Apple's and GNOME's product
names (iCloud, Live Photo, Face ID, Finder, GNOME, Flatpak), in Latin letters. They take particles directly, with no
space: "Versoを開く", "Immichで開く", "Finderで表示". The drive's folder names stay English (`../glossary.md`), named as
folders: "Uploadフォルダ", "Photosセクションを表示".

## Capitals

Japanese has none. Latin names keep the case they have ("iCloud", "API"). A badge the English writes in capitals as
Apple's Camera does keeps them: "LIVE".

## Punctuation

- **Full-width 、 and 。** in Japanese sentences; a sentence the English ends with a full stop ends with 。, a label
  without one has none.
- **Quotation marks: 「…」** for names of places, buttons and values ("「最近削除した項目」に移動", "「{name}」を削除しますか？"),
  as GNOME's Japanese and printed Japanese write them. Apple's “…” is not used.
- **Full-width ？ and （…）** inside Japanese text; half-width only inside Latin text and in GTK's mnemonic "(_A)".
- **A colon before a value** is half-width with a space, as Apple's and GNOME's Japanese write it: "サーバのバージョン: Immich
  {version}", "削除できませんでした: {error}".
- **The ellipsis** is the one character `…`, straight after the word: "共有…", "名称変更…".
- **No dashes for a pause** (AGENTS.md has no em-dashes, and Japanese's long dash goes with them): a colon, 、, parentheses or
  two sentences. A range of dates takes "～".
- **A list** joins with 、 ("{list}、{last}"); "and" is not written out.
- **No space between Japanese and Latin text, or around a placeholder:** "Immich {version}" keeps the space the English
  has between two Latin words, but "{app}を終了", "{count}項目", "iCloudに保存" have none, as Apple's Japanese writes them
  ("参加者をFaceTimeに追加", "%@を終了"). A unit after a number keeps the English space where the English has one
  ("50 MB", "1024 px"); a percentage has none ("{percent}%").

## Verbs

- **Buttons and menu items** are a noun of action (削除, 共有, 追加, 再試行) or object + を + noun (リンクをコピー, アルバムを
  削除), as on both platforms. A switch that turns something on is "…をオンにする".
- **A status is ongoing, with 中:** "ダウンロード中…", "アップロード中", "確認中…", "一時停止中", "{count}件実行中". Never a
  command.
- **A message after a done action** is past polite: "名前を保存しました", "リンクをコピーしました".
- **Cannot** is "…できません" (now) or "…できませんでした" (an attempt that failed): "サーバに接続できません",
  "保存できませんでした".

## Numbers, dates and units

- **Numbers** take Western digits; a count comes with its counter, written straight after the number: `{count}枚の写真`,
  `{count}本のビデオ`, `{count}項目`, `{count}個のアルバム`, `{count}人`, `{count}件` (jobs, files, results).
- **Dates and times** come from the system's formatters in the person's language. Where a text assembles one, Japanese
  order is used: "{year}年{month}{day}日", the month's name being the system's ("3月"); a weekday follows after a space;
  a range takes ～.
- **Times** are the 24-hour clock, from the system.

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped.
- **Move them** where Japanese word order wants them, which is often: "{reach} through {count} links" is
  "{reach}（{count}件のリンク）", "Added {count} items to “{album}”" is "{count}項目を「{album}」に追加しました".
- **A placeholder takes a particle,** never an ending: "{app}を開く", "{server}に接続中".
- A value that is a sentence ({error}, {reason}) follows a colon or stands in parentheses, so its own language (often
  English) reads apart.

## Plurals

Japanese has one form (`nplurals=1; plural=0;`): a plural entry gets one translation, written for any count, 1
included: "{count}項目を削除しますか？". The counter carries the count; no word changes with it.

## Length

Japanese is shorter on screen than English in characters, but each character is wider; a button keeps to the English's
width. Drop words a title does not need ("アルバムを削除", not "このアルバムを削除する"), and prefer the platforms' short forms
("完了" for Done, "情報" for Info).

## Mnemonics

GTK's texts mark a key with `_` before a letter (`_Edit Sidebar`). Japanese, which has no Latin letter of its own,
writes the letter after the text in parentheses, as GNOME's Japanese does: "サイドバーを編集(_E)", "キャンセル(_C)",
before an ellipsis: "ロック解除(_U)…". The letter is the English's, so a person who knows the English keys keeps
them; the English gives no two items of one menu or dialog the same letter, so neither does the Japanese. Apple's
texts have no mnemonics, and none is added.

## Where Verso differs from Immich

Immich's Japanese is the server's, and many of its terms are Verso's too (タイムライン, アーカイブ, スタック, 共有リンク, 外部
ライブラリ, APIキー, パートナー). It differs where Apple's Japanese, which most readers know, names the thing otherwise:
- **サーバ, フォルダ, ユーザ,** not サーバー, フォルダー, ユーザー (above).
- **ビデオ, not 動画;** メモリー, not 思い出; 場所, not 撮影場所; マップ, not 地図: Apple's Photos.
- **サインイン and サインアウト,** not ログイン and ログアウト.
- **名称変更, not リネーム;** すべてを選択, not 全て選択; 新規アルバム, not 新たなアルバム: Apple's words.
- **ロックされたフォルダ,** not 鍵付きフォルダー (above).
- **写真の内容** for the search by what photos show is Immich's own good choice, kept for Context and What Photos Show.

## Terms

The Japanese for each term of `../glossary.md`, in the form a sentence needs.

**Names never translated:** Verso, Verso for Immich, Verso Drive (`ドライブ` for "the drive"), Verso Dev, Verso
Gallery, Immich (`Immichサーバ`, `Immichリンク`), Immich Mount, Immich Drive, Immich Crosslink, iCloud, Live Photo, Face ID,
Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak.

**The drive's folders:** Photos, Albums, People, Places, Favorites, Archive, Upload, before a noun that says what they
are: "Peopleセクションを表示", "Uploadフォルダを表示".

| English | ja |
|---|---|
| Library | ライブラリ |
| Timeline | タイムライン |
| Photo | 写真 (`{count}枚の写真`) |
| Video | ビデオ (`{count}本のビデオ`) |
| Item | 項目 (`{count}項目`) |
| Asset | Not used: `写真`, `ビデオ` or `項目` |
| Picture | 画像 |
| Album | アルバム (`{count}個のアルバム`) |
| Shared Album | 共有アルバム |
| Shared Link | 共有リンク; 公開リンク for Public Link |
| Partner Sharing, Partner | パートナー共有; パートナー |
| People, Person | ピープル (the page); 人物 |
| Places, Place | 場所 |
| Map | マップ |
| Memories, Memory | メモリー |
| Tags, Tag | タグ; タグ付け (the verb) |
| Folders | フォルダ |
| Archive (the page) | アーカイブ |
| Archive, Unarchive (the actions) | アーカイブ; アーカイブ解除 |
| Favorites, Favorite | お気に入り; お気に入りに追加, お気に入りから取り除く |
| Locked Folder | ロックされたフォルダ |
| PIN code | PINコード; PIN |
| Trash (Linux) | ゴミ箱; ゴミ箱に入れる; ゴミ箱を空にする |
| Recently Deleted (Apple) | 最近削除した項目 |
| Restore | 復元 |
| Delete Permanently | 完全に削除 |
| Upload | アップロード |
| Back Up, Backup | バックアップ; 今すぐバックアップを作成 |
| Free Up Space | 空き容量を増やす |
| Stack, Unstack, Remove from Stack | スタック, スタックにまとめる; スタックを解除; スタックから取り除く |
| Duplicates | 重複項目 |
| Smart Search | スマート検索 |
| Smart Album | スマートアルバム |
| Context (Mac), What Photos Show (Linux) | 写真の内容 |
| File Name | ファイル名 |
| Description | 説明 |
| Text in Images, Text in Photos | 画像内のテキスト; 写真内のテキスト |
| Location | 位置情報; 位置情報を調整 |
| Date and Time | 日付と時刻; 日付と時刻を調整 |
| External Library | 外部ライブラリ |
| Server | サーバ (`サーバアドレス`) |
| API Key | APIキー |
| Sign In, Sign Out | サインイン; サインアウト |
| Sign-in | サインイン; サインイン情報 for what is kept |
| Account | アカウント |
| Password | パスワード |
| User | ユーザ |
| Administration | 管理; 管理者 |
| Explore | 探索 |
| Utilities (Linux) | ユーティリティ |
| Photos (the app) | 写真 (`「写真」`) |
| Library, Collections, Albums (Photos' tabs) | ライブラリ, コレクション, アルバム |
| Hidden | 非表示 |
| Media Types | メディアタイプ |
| Finder | Finder (`Finderで表示`) |
| Files (GNOME) | ファイル (`「ファイル」で開く`) |
| Files (iPhone, iPad) | ファイル (`「ファイル」App`) |
| Menu bar | メニューバー |
| Top bar | トップバー |
| Sidebar | サイドバー |
| Settings (the system's) | 設定 |
| System Settings | システム設定 |
| Settings, Preferences (Verso's) | 設定 |
| Shortcuts | ショートカット |
| Keyboard Shortcuts | キーボードショートカット |
| Widget | ウィジェット |
| Live Activity | ライブアクティビティ |
| Home Screen, Lock Screen | ホーム画面; ロック画面 |
| Top Shelf | トップシェルフ |
| Keychain (Apple), keyring (GNOME) | キーチェーン; キーリング |
| Notification | 通知 |
| App | アプリ |
| App grid, dash | アプリグリッド; Dash |
| Browser | ブラウザ |
| Web app | Webアプリ |
| Thumbnail | サムネイル |
| Preview | プレビュー |
| Original | オリジナル |
| Cache | キャッシュ |
| Mount, Unmount | マウント; アンマウント |
| Share | 共有 |
| Copy Link | リンクをコピー |
| Copy Immich Link | Immichリンクをコピー |
| Open in Immich | Immichで開く |
| Show in {app} | {app}で表示 |
| Download | ダウンロード |
| Delete | 削除 |
| Remove | 取り除く |
| Remove from Album | アルバムから取り除く |
| Add to Album | アルバムに追加 |
| New Album | 新規アルバム |
| Select, Select All | 選択; すべてを選択 |
| Zoom In, Zoom Out | 拡大; 縮小 |
| Edit | 編集 |
| Rename | 名称変更 |
| Cancel | キャンセル |
| Done | 完了 |
| Undo | 取り消す |
| Open, Close | 開く; 閉じる |
| Quit {app} | {app}を終了 |
| Check for Updates | アップデートを確認 |
| Turn On, Turn Off | オンにする; オフにする |
| Try Again | やり直す |
| Learn More | 詳しい情報 |
