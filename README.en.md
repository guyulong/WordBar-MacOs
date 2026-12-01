# WordBar · 词隙

[简体中文](README.md) · [Download for macOS](https://github.com/guyulong/WordBar/releases/latest)

WordBar is an offline vocabulary trainer for the macOS menu bar. Start a round to see an English word, recall its meaning, then reveal the answer and rate your recall with ✓ or ✗.

<p>
  <img src="docs/images/study-card.png" alt="A WordBar study card with US and UK IPA, a Chinese definition, and rating buttons" width="315">
  <img src="docs/images/review-quiz.png" alt="A WordBar quiz asking the learner to choose the matching meaning" width="423">
</p>

## Download and open

1. Download `WordBar-*-macOS-universal.zip` from [GitHub Releases](https://github.com/guyulong/WordBar/releases/latest). It runs on macOS 13 or later on Apple silicon and Intel Macs.
2. Unzip it, move the app to Applications, and open it. Click the book icon at the top of the screen to start.
3. This build uses an ad hoc signature and has not been notarized by Apple. If macOS blocks the first launch, check the download source and the SHA-256 file on the release page. If you trust the app, choose **Open Anyway** under **System Settings → Privacy & Security**. [Apple’s instructions](https://support.apple.com/en-us/102445)

## Study and quiz

- **Study in the menu bar.** A round defaults to 10 words, with a new word every 30 seconds. Click a word to reveal its meaning and rate it. Click the meaning for the full card with US and UK IPA and audio. You can change the round size, rotation, order, and display. Four-button ratings open the card directly.
- **Review at the right time.** By default, due words appear before new ones. FSRS-6 uses your ratings to schedule each word. Unrated words return to the back of the queue.
- **Quiz yourself in both directions.** Right-click to quiz today’s words or all studied words. You can also enable a quiz at the end of every round. Questions mix word-to-meaning and meaning-to-word prompts, with priority for words you have repeatedly forgotten. Quiz answers are saved separately.
- **Switch languages.** Choose Chinese or English in **Settings → 语言 / Language**. Study content uses the original deck text. The same right-click menu also lets you quit WordBar.

## Decks and import

| Built-in deck | Entries |
| --- | ---: |
| Everyday English | 301 |
| CET-4 | 4,025 |
| CET-6 | 5,278, including 1,253 additional CET-6 entries |

CET-4 and CET-6 share progress for overlapping words. To import your own list, go to **Settings → Import word list** and select a UTF-8 CSV or TSV. The first column is the word or phrase and the second is its meaning. The header is optional. Reimporting a file with the same name updates that deck and retains study history.

```csv
word,meaning
follow up,跟进
receipt,收据
```

Decks, settings, study history, and quiz answers are stored locally in `~/Library/Application Support/local.wordbar.WordBar/learning.sqlite3`. Audio uses voices installed in macOS.

## Build from source

Use a Mac with Xcode and Swift 5.10 or later. Run these commands in the project root:

```sh
swift test
./Scripts/build-app.sh
```

The script builds and verifies a universal application for arm64 and x86_64 and packages it in a ZIP under `dist/`. The first build fetches the pinned Swift dependency.

## Data and acknowledgments

- The CET decks are adapted from CETVocabulary under CC BY-NC-SA 4.0. [Source and license](Sources/WordBarCore/Resources/VOCABULARY-NOTICES.txt)
- The pronunciation data comes from ipa-dict with supplementary transcriptions. The original sources retain their respective licenses. Some entries use automated transcription. [Pronunciation notices and licenses](Sources/WordBarCore/Resources/PRONUNCIATION-NOTICES.txt)
- Spaced repetition is powered by Swift FSRS. [swift-fsrs](https://github.com/open-spaced-repetition/swift-fsrs)
