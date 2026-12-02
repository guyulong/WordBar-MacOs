# 词隙 WordBar-MacOs · macOS 菜单栏英语背单词

[English](README.en.md) · [下载 macOS 通用版 DMG](https://github.com/guyulong/WordBar-MacOs/releases/latest)

词隙是一款离线的 macOS 菜单栏英语背单词应用，适合日常英语学习和大学英语四六级（CET-4 / CET-6）备考。内置英语词汇卡片，支持英美音标与发音、FSRS 间隔复习和单词测验。开始一轮后，英文直接出现在屏幕顶部，点击即可查看释义并评分。

| 看到英文，先回想词义 | 点击英文，看释义并评分 |
| :---: | :---: |
| <img src="docs/images/menu-bar-word.png" alt="菜单栏当前展示英文 commute" width="184"> | <img src="docs/images/menu-bar-rating.png" alt="菜单栏原位显示通勤・上下班，旁边有勾和叉" width="184"> |

点 ✓ 表示记得，点 ✗ 表示忘了。想看完整释义、英美音标或听发音，再点一下中文释义。

## 下载和打开

1. 前往 [GitHub Releases](https://github.com/guyulong/WordBar-MacOs/releases/latest)，下载 `WordBar-*-macOS-universal.dmg`。通用版支持 macOS 13 或更新版本，适用于 Apple 芯片和 Intel Mac。
2. 打开 DMG，把「词隙.app」拖到「应用程序」，然后从「应用程序」打开词隙。启动后点击屏幕顶部的书本图标。
3. 此版本使用 ad hoc 签名，未做 Apple 公证。若 macOS 阻止首次打开，请核对下载来源和同页提供的 `.dmg.sha256` 校验文件。确认信任应用后，可在「系统设置 → 隐私与安全性」选择「仍要打开」。[Apple 的说明](https://support.apple.com/zh-cn/102445)

发布页也提供 ZIP，解压后可将应用移到「应用程序」。

## 学习和测验

- **间隔复习**。FSRS-6 根据评分记录计算下次复习时间。定时换走或点「稍后再看」的词回到本轮队尾，等待评分。
- **双向选择题**。右键菜单栏可测验今日所学或全部历史。题目混合看词选释义和看释义选词，优先抽取多次点过「忘了」的词，答题结果单独保存。
- **菜单栏操作**。右键菜单可以打开设置或退出。打开学习卡片后，两档评分用数字键 1–2，四档用 1–4，按 → 稍后再看。

<p>
  <img src="docs/images/study-card.png" alt="词隙学习卡片，展示 tomato 的英美音标、释义和评分按钮" width="315">
  <img src="docs/images/review-quiz.png" alt="英文界面的复习测验，展示看英文选释义的题型" width="423">
</p>

## 1.3.0 学习概览与错题重测

打开空闲面板即可看到今天已学的词数，以及最近七天的学习记录。把鼠标停在柱条上可以查看当天的词数。统计涵盖全部词库，按本机日期计算，同一词当天多次评分只计一次。

测验中可按数字键 1–4 选择对应选项，按回车进入下一题。成绩页会列出错词、正确释义和当时选的答案。点「重测错题」只练刚才答错的题，题序和选项会重新打乱。测验记录独立保存，FSRS 仍按学习时的评分安排复习。

<p>
  <img src="docs/images/study-overview.png" alt="学习面板展示今日词数和最近七天的学习记录" width="330">
  <img src="docs/images/quiz-results.png" alt="测验成绩页展示错词、误选答案和重测入口" width="390">
</p>

## 可配置项

点词隙面板右上角的齿轮，或右键菜单栏中的词隙入口选择「设置…」。设置保存在本机。

| 选项 | 默认值 | 可选项与效果 |
| --- | --- | --- |
| 学习词库 | 日常英语 | 在开始学习前从面板选择日常英语、四级、六级或已导入的词库。 |
| 语言 | 中文 | 可切换至 English，立即更新界面文字，词语和释义沿用原文。 |
| 每轮词数 | 10 | 可设为 1–100 个词，下轮生效。「今日所学」和「全部历史」的手动测验也以此为题数上限。 |
| 出词顺序 | 先复习，再学新词 | 可切换穿插学习，每复习 3 个到期词，加入 1 个新词。下轮生效。 |
| 评分方式 | 两档 | 两档为「忘了 / 记得」，四档为「忘了 / 困难 / 良好 / 简单」。四档直接展开卡片。 |
| 点击单词后 | 菜单栏释义 | 两档模式可选原位显示释义并评分，或直接展开卡片。 |
| 换词方式 | 定时 | 可选手动换词。定时模式下，查看释义、打开卡片或设置时暂停计时。 |
| 停留时间 | 30 秒 | 定时模式下可设为 1–3,600 秒。 |
| 完成本轮后自动测验 | 关闭 | 开启后，评完本轮最后一个词会进入本轮测验。也可随时从右键菜单手动出题。 |

<img src="docs/images/settings.png" alt="词隙设置页，包含语言、学习轮次、评分、换词和词表导入" width="432">

## 词库与个人词表

| 内置词库 | 词条数量 |
| --- | ---: |
| 日常英语 | 301 |
| 四级 | 4,025 |
| 六级 | 5,278，包含 1,253 个六级新增词 |

四级和六级的重合词共享学习进度。在「设置 → 导入词表」中选择 UTF-8 编码的 CSV 或 TSV 文件。第一列是词语，第二列是释义，可省略表头。再次导入同名文件会更新该个人词库，保留已有的学习进度。

```csv
词语,释义
follow up,跟进
receipt,收据
```

词库、设置、学习记录和测验结果保存在本机的 `~/Library/Application Support/local.wordbar.WordBar/learning.sqlite3`。朗读使用本机安装的 macOS 语音。

## 从源码构建

需要完整的 Xcode 和 Swift 5.10 或更新版本。在项目根目录运行：

```sh
swift test
./Scripts/build-app.sh
```

脚本将 arm64 和 x86_64 合并成通用应用，在 `dist/` 生成应用和 ZIP，并验证签名和解压结果。首次构建需要联网下载固定版本的 Swift 依赖。

## 数据与致谢

- 四、六级词表改编自 CETVocabulary，采用 CC BY-NC-SA 4.0。[来源和许可](Sources/WordBarCore/Resources/VOCABULARY-NOTICES.txt)
- 英美音标来自 ipa-dict 及补充转写，各来源沿用各自的许可。词典包含地区异读，部分词条采用自动转写。[音标数据和许可](Sources/WordBarCore/Resources/PRONUNCIATION-NOTICES.txt)
- 间隔复习使用 Swift FSRS。[swift-fsrs](https://github.com/open-spaced-repetition/swift-fsrs)
