# 회의노트 (Meeting Notes)

[English](README.md) | [한국어](README.ko.md)

A Mac and iPhone app that records Korean meetings, writes down what was said, separates the speakers, and turns the text into a summary, decisions and to-dos.

- Recording, transcription and speaker separation run on the device. No account or key is needed.
- Summaries are optional. They use the Claude Code you are already signed in to on your Mac, or your own Gemini API key.
- The app asks before it sends anything, once per destination. A meeting marked "이 맥에서만" (this Mac only) is never sent.

The interface is in Korean and transcription is set to Korean (`ko-KR`). Download the Mac app from [Releases](https://github.com/TAEW00KIM/meeting-notes/releases/latest), or build it yourself. The iPhone app is source only.

![A finished meeting on the Mac](docs/screenshots/mac-meeting.png)

*Meetings on the left, summary and to-dos in the middle, the transcript on the right. The meetings, names and conversations in the screenshots are made up.*

## What it does

- Records your microphone and the Mac's sound as two separate tracks, so your voice and the other side of a video call do not mix. Start and stop from the menu bar or with Control+Option+R in any app.
- Shows the text while you record, and lets you take notes next to it.
- After you stop, transcribes the recording again and separates up to eight voices on each track. Type the attendees before you record and the app asks who said what, showing the line it relied on. A name is used only after you confirm it. You can also enroll your own voice so the app can find you.
- Makes a summary, decisions, to-dos and topics. Every item links to the sentences it came from. Items without a source are dropped, and an owner or due date that was not said in the meeting is left empty.
- Plays the recording from any sentence. You can correct sentences and speakers, search all meetings, and copy a meeting as Markdown.
- Takes existing recordings: drop an audio or video file on the window.
- Corrects names and terms from your own glossary.
- Keeps recording in small pieces, so a crash or a forced quit loses little.
- Lets Claude Code or another MCP client read your meetings, if you turn it on (read only).
- Prints a "meeting receipt": how long the meeting took, how much of it was talk and silence, and, for video calls, how long you spoke.

| Recording | iPhone |
| --- | --- |
| ![Recording on the Mac](docs/screenshots/mac-recording.png) | <img src="docs/screenshots/iphone-meeting.png" alt="A meeting on the iPhone" width="300"> |

## What it does not do

- Other languages. The interface, the transcription and the summary prompt are Korean.
- Summaries without Claude Code or a Gemini key. You still get the transcript, speakers, playback and search.
- Reliable results in noisy places. Words from people far from the microphone go missing, and a loud neighbouring table can show up as another speaker. When people talk over each other, the shared part goes to one of them.
- Phone calls. iOS does not let apps record them.
- Syncing. Meetings go from the iPhone to the Mac, and only the summary comes back.

The Mac app was built and tried on an M4 MacBook with macOS 27.3. It does not support Intel Macs, and macOS 26 was not tried. The iPhone app was tested mostly in the simulator, and how fast it separates speakers on a real iPhone was not measured.

## Before you record

Tell everyone who is there that you are recording, and get their agreement first. That is your job, not something the app can do for you. The app reminds you at the start of a recording.

## Where sound and text go

| When | What | Where |
| --- | --- | --- |
| Always | Recordings, text, notes, summaries, glossary | On your device. On the Mac in `~/회의노트 자료`, one folder per meeting, readable only by your user account |
| First recording, import or voice enrollment | Nothing from the meeting. The app downloads the speaker models (about 120 MB) | From huggingface.co, which sees your IP address |
| First transcription | Nothing from the meeting. macOS or iOS downloads its Korean speech model | From Apple |
| You allow Claude Code for summaries (Mac) | Transcript, notes, glossary, date, speaker names and the attendees you typed. Not the recording | Anthropic, through your own Claude Code |
| You enter a Gemini key and allow it | Speech parts of the recording, transcript, notes, glossary, date, speaker names and the attendees you typed | Google, with your own key |
| Update checks are on, once a day, or you click "지금 확인" (Mac) | Nothing from your meetings. The app's version is shown, and the list of versions and the new app are downloaded | github.com, which sees your IP address |
| You turn on "맥에서 보기" (show on Mac) on the iPhone | Whole meetings, including ones already recorded. Not those marked "이 아이폰에서만" (this iPhone only) | Your own iCloud, removed once your Mac has it |
| You connect an MCP client | The meetings it asks for | That client and the model provider it uses |

The app has no server, account, ads or analytics. Requests to Google ask it not to store them, but Google may keep logs for abuse detection, and content sent with an unpaid key may be used to improve its products. Details: [PRIVACY.en.md](PRIVACY.en.md).

API keys are kept in the keychain. Your enrolled voice is stored as numbers in a file on that device, only if you enroll it, and is marked to be left out of backups.

## Install the Mac app

You need a Mac with Apple silicon and macOS 26 or later.

1. Download the `.dmg` from [Releases](https://github.com/TAEW00KIM/meeting-notes/releases/latest) and open it.
2. Drag 회의노트 to Applications and open it from there. Opened straight from the disk image, it cannot be registered in Claude Code as an MCP server. macOS asks once whether to open an app from the internet. The app is signed and notarized by Apple.
3. "예시 회의 보기" (show sample meeting) opens a made-up meeting so you can look around.

When you first record, macOS asks for the microphone, and for system audio if you want the other side of a call.

The app asks once whether to look for a new version each day. When there is one it tells you, and it downloads and replaces itself only after you click. If a meeting is being recorded or summarized, it waits until that is done. You can turn this off or check right away in Settings > 업데이트. Your meetings and settings stay.

Versions 0.1.0 and 0.1.1 cannot do this yet, so replace the app in Applications by hand once. An app you built yourself does not check for updates either.

The downloaded app cannot receive meetings from the iPhone app. That needs iCloud under your own developer account, so build both apps yourself for it.

## Build the Mac app

You need the same kind of Mac, and:

- Xcode 27.3 (Swift 6.4), the version this was built with. Older versions were not tried
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

If you plan to sign with your own team or use the iPhone app, set up [your own identifier](#your-own-identifier-and-team) before the first build.

```bash
git clone https://github.com/TAEW00KIM/meeting-notes.git
cd meeting-notes
tools/build.sh
cp -R build.noindex/Build/Products/Release/Notetaker.app /Applications/회의노트.app
open /Applications/회의노트.app
```

When you build again, quit the app and delete the old one from Applications before copying, or `cp` puts the new app inside it.

No developer account is needed. The build is signed for your Mac only, so do not hand the app to others. After you rebuild, macOS may ask again for the microphone and for the saved key, because the signature has changed. Signing with your own team avoids that (see [Your own identifier and team](#your-own-identifier-and-team)).

An app you build uses the same meetings folder as the downloaded one, but its own settings, permissions and keys. Do not run both at the same time. If you run it from Xcode, the Debug build is a test version that shows only in the menu bar and has no iCloud.

## What each option needs

| | What you need | Without it |
| --- | --- | --- |
| Transcription on the device | Nothing. Uses Apple's Korean speech model | Always there |
| A second on-device model (Mac) | A 602 MB download in Settings > 받아쓰기 (transcription) | Apple's model is used |
| Summaries with Claude Code (Mac) | [Claude Code](https://code.claude.com/docs/en/setup) installed in `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`, signed in with a subscription (`claude auth login`). Uses your plan's allowance. Sign-ins with an API key are not used. If Claude Code lives elsewhere, link it: `ln -s "$(which claude)" ~/.local/bin/claude` | The app uses Gemini if you gave it a key. If not, it stops after the transcript and shows how to connect one |
| Transcription and summaries with Gemini | A [Gemini API key](https://aistudio.google.com/api-keys), entered in Settings > 정리 (summary). Google bills your account. One permission covers both: recordings are sent for transcription too | Transcription stays on the device |

If Gemini cannot be reached or refuses the recording, the app transcribes on the device and says so. If a summary fails, the transcript stays and the app shows why. A meeting that failed with Claude is not sent to Gemini instead. If you never picked a summary method and Claude Code is signed out, later meetings use Gemini, provided you gave it a key and allowed it.

Claude Code runs with its tools, MCP servers, hooks and saved history turned off, and the app stops it if any tool shows up.

## Build the iPhone app

For a simulator, run `xcodegen generate`, open `Notetaker.xcodeproj`, choose the `NotetakerPhone` scheme and a simulator, and run. For your own iPhone:

1. `cp Config/Local.sample.xcconfig Config/Local.xcconfig`, then put in your own identifier and team.
2. `xcodegen generate`, open `Notetaker.xcodeproj`, choose the `NotetakerPhone` scheme and your iPhone, and run.

`xcodegen generate` rewrites the Xcode project, so keep signing changes in `Config/Local.xcconfig`.

Without iCloud, the iPhone app works on its own. Sending meetings to the Mac needs a paid developer account: uncomment the three iCloud lines in `Config/Local.xcconfig` and build both apps with the same identifier. Build each once in Xcode first, with the Mac app in the Release configuration, so that Xcode can create the iCloud container and profiles. This path was not tried from this repository.

## Your own identifier and team

`Config/App.xcconfig` holds the defaults. Put your values in `Config/Local.xcconfig`, which git ignores. The identifier (`APP_ID`) also names the keychain entry, the settings, the downloaded transcription model, your enrolled voice and the iCloud container, so pick it once and keep it.

## Let other tools read your meetings

Settings > 다른 도구 (other tools) registers the app's MCP server with Claude Code. For other clients, add this command as a stdio server:

```bash
/Applications/회의노트.app/Contents/MacOS/Notetaker --mcp
```

It has three tools: `list_meetings`, `read_meeting` and `search_meetings`. They only read, no port is opened, and meetings marked "이 맥에서만" are left out. Text from meetings is marked as data, not instructions, but a model can still be misled by what was said in a meeting, so be careful with clients that can also act.

## Tests

```bash
tools/test.sh                 # shared code, Mac app, MCP server
tools/phone.sh "iPhone 17"    # iPhone app in a simulator
```

The tests use fake servers and generated sound. They do not touch the microphone, the keychain or your meetings. The MCP test needs `python3`, which comes with Xcode. Without a name, `tools/phone.sh` lists your simulators.

## Code

- `NotetakerKit/`: shared by both apps. Recording, transcription, speakers, summaries, storage, the meeting receipt.
- `App/`: the Mac app. `App/MCP/` is the MCP server and `App/Updates/` checks for new versions.
- `iPhone/`: the iPhone app and its Lock Screen activity.
- `docs/design.md`: how it is put together and why (Korean).

Comments and test names are in Korean.

## Models and libraries

| | Made by | License |
| --- | --- | --- |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.8 | Fluid Inference | Apache 2.0 |
| [Sparkle](https://github.com/sparkle-project/Sparkle) 2.11.1, updates (Mac) | Sparkle Project | MIT |
| [Nemotron 3 Diarization](https://huggingface.co/nvidia/Nemotron-3-Diarization), speaker separation | NVIDIA, CoreML version by Fluid Inference | OpenMDW 1.1 |
| [speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1), voice features | pyannote, WeSpeaker, BUT Speech@FIT, CoreML version by Fluid Inference | CC BY 4.0 |
| [Cohere Transcribe 2.0 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano), optional transcription | Cohere, CoreML version by Fluid Inference | Apache 2.0 |

The models are not in this repository. The app downloads them from fixed versions. Full notes: [NOTICE.md](NOTICE.md) (Korean).

The voices in the sample meeting were generated with Gemini.

## License

[MIT](LICENSE)
