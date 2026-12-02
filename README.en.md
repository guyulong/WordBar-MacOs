# WordBar-MacOs · English Vocabulary Flashcards for macOS

[简体中文](README.md) · [Download the macOS DMG](https://github.com/guyulong/WordBar-MacOs/releases/latest)

WordBar (词隙) is an offline English vocabulary trainer for the macOS menu bar. Learn with English–Chinese flashcards for everyday English and CET-4 or CET-6 exam prep, with FSRS spaced repetition, US and UK pronunciation, and vocabulary quizzes. Start a round to see a word at the top of the screen. Click it to check the meaning and rate your recall.

| See the word and recall its meaning | Click the word to reveal the answer and rate it |
| :---: | :---: |
| <img src="docs/images/menu-bar-word.png" alt="The macOS menu bar shows the word commute" width="184"> | <img src="docs/images/menu-bar-rating.png" alt="The same menu bar item shows the Chinese meaning with check and cross buttons" width="184"> |

Click ✓ if you remembered it or ✗ if you forgot it. Click the meaning to open the full card and see or hear the US and UK pronunciations.

## Download and open

1. Download `WordBar-*-macOS-universal.dmg` from [GitHub Releases](https://github.com/guyulong/WordBar-MacOs/releases/latest). It runs on macOS 13 or later on Apple silicon and Intel Macs.
2. Open the DMG, drag the app to Applications, then open it from Applications. Click the book icon at the top of the screen to start.
3. This build uses an ad hoc signature and has not been notarized by Apple. If macOS blocks the first launch, check the download source and the `.dmg.sha256` file on the release page. If you trust the app, choose **Open Anyway** under **System Settings → Privacy & Security**. [Apple’s instructions](https://support.apple.com/en-us/102445)

The release page also offers a ZIP. Unzip it and move the app to Applications.

## Study and quiz

- **Spaced repetition.** FSRS-6 uses your ratings to schedule each word. Words skipped by the timer or the **See later** button return to the end of the current queue.
- **Two-way quizzes.** Right-click to quiz today’s words or all studied words. Questions mix word-to-meaning and meaning-to-word prompts, with priority for words you have repeatedly forgotten. Answers are saved separately.
- **Menu bar controls.** The right-click menu also opens Settings or quits WordBar. In the full card, use keys 1–2 or 1–4 to rate the word and → to see it later.
- **Correct a rating.** Right-click and choose **Undo Rating for “word”** to bring the last rated word back and rate it again. This works with both rating scales, even after the last word until you continue or end the round. Close any open quiz first.
- **Take a break.** Right-click and choose **Pause Round**. Click the pause icon to resume at the same English word.
- **Resume after quitting (1.5.0).** If you left words unrated, click the book icon after relaunching to see the previous deck and how many words you rated. Choose **Resume last round** to pick up at the same English word. The queue includes any changes from skips or timed rotation. **End last round** lets you choose a deck again and keeps your ratings. This applies to rounds started after upgrading.

<p>
  <img src="docs/images/study-card.png" alt="A WordBar study card with US and UK IPA, a Chinese definition, and rating buttons" width="315">
  <img src="docs/images/review-quiz.png" alt="A WordBar quiz asking the learner to choose the matching meaning" width="423">
</p>

## Study overview and quiz retries in 1.3.0

Open the idle panel to see how many words you studied today and on each of the last seven days. Hover over a bar for the daily count. Each word counts once per local calendar day across all decks, even if you rated it several times.

Use keys 1–4 to choose an available answer and Return to advance. The results show each missed word, its meaning, and your original choice. **Retry missed words** starts a fresh attempt with just those questions and shuffles the questions and options. Quiz answers are recorded separately. FSRS schedules reviews from study ratings.

<p>
  <img src="docs/images/study-overview-en.png" alt="Today's word count and the last seven days of study in dark mode" width="330">
  <img src="docs/images/quiz-results-en.png" alt="Quiz score, missed words, and the retry action in dark mode" width="390">
</p>

## Settings

Click the gear in the WordBar panel or right-click the menu bar item and choose **Settings…**. Your preferences are saved on this Mac.

| Setting | Default | Options and behavior |
| --- | --- | --- |
| Deck | Everyday English | Before starting a round, select Everyday English, CET-4, CET-6, or an imported deck in the panel. |
| Language | Chinese | Switch to English at any time. The interface updates immediately and deck content uses its original text. |
| Round size | 10 | Set 1–100 words per round. Changes apply to the next round. The same value limits manual quiz length. |
| Study order | Reviews first | Or mix one new word in after every three due words. Changes apply to the next round. |
| Rating buttons | Two | Two ratings are **Forgot / Remembered**. Four ratings are **Again / Hard / Good / Easy** and open the full card. |
| When a word is clicked | Menu bar meaning | With two ratings, choose between revealing and rating the word in the menu bar or opening the full card. |
| Advance words | On a timer | Or advance manually. The timer pauses while viewing the meaning, the card, or Settings. |
| Time per word | 30 seconds | Set 1–3,600 seconds when timed rotation is on. |
| Start a quiz after each round | Off | Turn on to quiz the words from the completed round. You can also start a manual quiz from the right-click menu. |

<img src="docs/images/settings.png" alt="WordBar settings in Chinese, showing language, study rounds, ratings, word rotation, and importing word lists" width="432">

## Decks and import

| Built-in deck | Entries |
| --- | ---: |
| Everyday English | 301 |
| CET-4 | 4,025 |
| CET-6 | 5,278, including 1,253 additional CET-6 entries |

CET-4 and CET-6 share progress for overlapping words. To import your own list, go to **Settings → Personal word list → Import file…** and select a UTF-8 CSV or TSV. The first column is the word or phrase and the second is its meaning. The header is optional. Reimporting a file with the same name updates that deck and retains study history.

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
