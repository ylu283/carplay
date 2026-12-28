# CarPlay 歌词卡片

开车时用 Spotify 听歌，CarPlay Dashboard 上会多出一张歌词卡片，随播放进度逐行显示歌词：上面是当前行，下面是下一行。同一张卡片也出现在 iPhone 锁屏上。

这是一个自己编译、自己安装的个人 iPhone App，不上架 App Store。

## 它怎么工作

- App 每 2 秒向 Spotify 读一次播放状态（曲目、进度、是否在播放）。
- 按曲名和歌手到 [LRCLIB](https://lrclib.net) 找同步歌词，找到的歌词存在手机上，下次不用再查。
- 歌词以实时活动（Live Activity）的形式显示，CarPlay 把它放到 Dashboard 上。
- 暂停时卡片变暗并停在当前行；切歌或拖动进度后自动校准。
- 没有同步歌词的歌、间奏期间，卡片显示占位「♪」。

卡片只在行程之内存在：连上 CarPlay 时开始，断开时结束。可以在 App 里手动点「开始」「停止」，也可以用快捷指令自动化让它自己来。

## 需要什么

| | |
|---|---|
| Spotify | Premium 账号。Spotify 要求开发者应用的所有者是 Premium。 |
| iPhone | iOS 26 或更高，CarPlay 从这一版开始显示实时活动。App 最低能装在 iOS 18 上，但那样只有锁屏卡片。 |
| 车 | 支持 CarPlay。 |
| Mac | Xcode 16 或更高，另外装 `xcodegen` 和 `uv`：`brew install xcodegen uv` |
| Apple ID | 免费的就行。免费签名的 App 每 7 天要用 Mac 重新安装一次。 |

Spotify 的 Client ID 不在仓库里，每个人要建自己的 Spotify 应用，下面的向导会带着做。

## 安装

这套流程目前只在作者自己的 Mac 和 iPhone 上跑过。

### 1. 拿到代码，换一个 Bundle ID

```sh
git clone <本仓库地址> carplay
cd carplay
```

Bundle ID 在 Apple 那边只能登记在一个开发者账号名下，`local.lyricscard.k7x2q9` 已经被作者用了。把下面三处的 `k7x2q9` 换成你自己随便想的一串字符：

- `project.yml` 里的两处 `PRODUCT_BUNDLE_IDENTIFIER`（App 和 `.widget`）
- `scripts/spotify-setup.sh` 里的 `BUNDLE_ID`

### 2. 建 Spotify 应用

```sh
scripts/spotify-setup.sh
```

向导会打开 Spotify 开发者后台，一步步告诉你填什么，然后把 Client ID 存进 `.env`。最后一步会用它实际登录一次并读取一次播放状态，确认这个应用能用。

不需要 Client secret，不要复制它。

### 3. 填 Apple team ID

在 Xcode → Settings → Accounts 里登录你的 Apple ID，然后在 `.env` 里加一行：

```sh
APPLE_TEAM_ID='你的 10 位 team ID'
```

免费账号查 team ID 的一个办法：打开「钥匙串访问」，找到名字以 Apple Development 开头的证书，看它的"组织单位"一栏。

`.env` 已被 git 排除，不会进仓库。

### 4. 编译并装到手机上

iPhone 用线连上 Mac、解锁，并且已经打开开发者模式（设置 → 隐私与安全性 → 开发者模式）。

```sh
scripts/build-install.sh
```

只想编译不安装：`scripts/build-install.sh --no-install`。

第一次签名如果报错，用 Xcode 打开生成的 `LyricsCard.xcodeproj`，给两个 target 选上你的 team，连着手机运行一次，之后脚本就能用了。

第一次安装后，在手机的 设置 → 通用 → VPN 与设备管理 里信任你的开发者证书，App 才能打开。

### 5. 在手机上设置

1. 打开「歌词卡片」，点「登录 Spotify」。
2. 点「开始」，定位权限先选"使用 App 时允许"，再弹出时选"更改为始终允许"。
3. 用 Spotify 放一首歌，锁屏上应该出现歌词卡片。

想让它连上 CarPlay 自动出现、断开自动结束，照 [docs/自动开始与结束.md](docs/自动开始与结束.md) 建两条快捷指令自动化。这一步只在手机上操作。

## 日常使用

- 建好自动化后，上车连 CarPlay、放歌，十秒左右歌词卡片出现，不用碰手机。
- 没出现时：解锁手机，打开 App 点「开始」。
- 每 7 天重新安装一次：先在 App 里停止行程、把 App 从后台划掉，再跑 `scripts/build-install.sh`。登录状态和自动化都会保留。
- 出了问题：App 里的「最近的错误」和「导出日志」能说明发生了什么。

## 隐私

- 定位权限只用来让 App 在锁屏后继续运行。位置不读取、不保存、不上传。
- Spotify 的登录凭证存在 iPhone 钥匙串里，不离开手机。
- App 只连两个地方：Spotify（读播放状态）和 LRCLIB（按曲名、歌手查歌词）。没有自己的服务器。
- 日志记录卡片的更新时间、播放的曲目和遇到的问题，不含登录凭证和位置。

## 改代码

| 目录 | 内容 |
|---|---|
| `LyricsCore/` | 不依赖 iOS 的逻辑：歌词解析和查找、当前行的计算、Spotify 应答的解读。带测试。 |
| `App/` | iPhone App：行程的开始和结束、Spotify 登录和轮询、日志、快捷指令操作。 |
| `Widget/` | 歌词卡片的样子。 |
| `Shared/` | App 和卡片共用的数据。 |
| `scripts/` | Spotify 设置向导、编译安装脚本。 |

跑测试：

```sh
cd LyricsCore && swift test
```

Xcode 工程由 `project.yml` 生成（`xcodegen generate`），不在版本控制里。用词以 [GLOSSARY.md](GLOSSARY.md) 为准。
