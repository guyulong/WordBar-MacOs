# 词隙 · WordBar

[English](README.en.md) · [下载 macOS 通用版](https://github.com/guyulong/WordBar/releases/latest)

词隙是一款离线的 macOS 菜单栏背单词工具。开始学习后，菜单栏会显示一个英文单词。回想词义，再点它查看释义，用 ✓ 或 ✗ 完成一次复习。

<p>
  <img src="docs/images/study-card.png" alt="词隙学习卡片，展示 tomato 的美式音标、英式音标、释义和评分按钮" width="315">
  <img src="docs/images/review-quiz.png" alt="词隙英文界面的选择题测验，展示看英文选释义的题型" width="423">
</p>

## 下载和打开

1. 前往 [GitHub Releases](https://github.com/guyulong/WordBar/releases/latest)，下载 `WordBar-*-macOS-universal.zip`。通用版支持 macOS 13 或更新版本，适用于 Apple 芯片和 Intel Mac。
2. 解压后将「词隙.app」移到「应用程序」，再双击打开。启动后点击屏幕顶部的书本图标。
3. 此版本使用 ad hoc 签名，未做 Apple 公证。若 macOS 阻止首次打开，请核对下载来源和同页提供的 SHA-256。确认信任应用后，可在「系统设置 → 隐私与安全性」选择「仍要打开」。[Apple 的说明](https://support.apple.com/zh-cn/102445)

## 学习和测验

- **菜单栏快背**。默认每轮 10 个词、每 30 秒换词。点英文原位显示中文释义，可直接用 ✓ 或 ✗ 评分。再点释义可展开卡片，查看英式和美式 IPA 并试听。设置里可以调整词数、换词间隔、出词顺序和展示方式。四档评分会直接展开卡片。
- **间隔复习**。默认先复习到期词，再学新词。FSRS-6 根据每个词的评分记录计算下次复习时间。未评分的词留在本轮队尾。
- **双向选择题**。右键菜单栏即可测验今日所学或全部历史，也可以在设置中开启轮后自动测验。系统混合看词选释义和看释义选词两种题型，优先抽取多次点过「忘了」的词。答题结果单独保存。
- **中英文界面**。在「设置 → 语言 / Language」中即时切换。单词和释义沿用词库中的原文。右键菜单也可以随时退出词隙。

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
