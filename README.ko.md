# 회의노트

[English](README.md) | [한국어](README.ko.md)

한국어 회의를 녹음하고 받아쓴 뒤, 말한 사람을 나누고 요약, 결정한 것, 할 일로 정리하는 맥과 아이폰 앱입니다.

- 녹음, 받아쓰기, 사람 나누기는 기기 안에서 합니다. 가입이나 키가 필요 없습니다.
- 정리는 원할 때만 합니다. 맥에 로그인해 둔 Claude Code나 내 Gemini API 키를 씁니다.
- 밖으로 보내기 전에 보내는 곳마다 먼저 묻습니다. "이 맥에서만"으로 둔 회의는 보내지 않습니다.

맥 앱은 [Releases](https://github.com/TAEW00KIM/meeting-notes/releases/latest)에서 내려받거나 직접 빌드합니다. 아이폰 앱은 소스만 있습니다.

![맥에서 본 회의](docs/screenshots/mac-meeting.png)

*왼쪽이 회의 목록, 가운데가 요약과 할 일, 오른쪽이 받아쓴 글입니다. 그림 속 회의, 이름, 대화는 모두 지어낸 것입니다.*

## 할 수 있는 것

- 내 마이크와 맥에서 나는 소리를 따로 녹음합니다. 화상회의에서 내 말과 상대의 말이 섞이지 않습니다. 메뉴 막대나 Control+Option+R로 어느 앱에서든 시작하고 마칩니다.
- 녹음하는 동안 받아쓴 글이 보이고, 옆에 메모를 적을 수 있습니다.
- 마치면 녹음을 다시 받아쓰고, 내 쪽과 상대 쪽에서 각각 여덟 명까지 목소리를 나눕니다. 녹음하기 전에 참석자 이름을 적어 두면 누가 말했는지 근거와 함께 물어보고, 확인한 이름만 붙입니다. 내 목소리를 등록해 두면 나를 먼저 찾습니다.
- 요약, 결정한 것, 할 일, 주제별 내용으로 정리합니다. 항목마다 근거가 된 문장으로 갈 수 있습니다. 근거가 없는 항목은 싣지 않고, 회의에서 나오지 않은 담당과 기한은 비워 둡니다.
- 문장을 누르면 그 자리부터 들을 수 있습니다. 문장과 말한 사람을 고치고, 모든 회의에서 찾고, Markdown으로 복사합니다.
- 가지고 있는 녹음도 됩니다. 소리나 영상 파일을 창에 끌어다 놓습니다.
- 용어 사전에 적은 이름과 용어로 받아쓴 글을 바로잡습니다.
- 녹음을 작은 조각으로 저장해, 앱이 갑자기 꺼져도 잃는 부분이 적습니다.
- 켜 두면 Claude Code 같은 MCP 도구가 회의를 찾아 읽을 수 있습니다(읽기만).
- 회의 시간, 말한 시간과 침묵, 화상회의라면 내가 말한 시간까지 적은 "회의영수증"을 뽑습니다.

| 녹음 중 | 아이폰 |
| --- | --- |
| ![맥에서 녹음하는 화면](docs/screenshots/mac-recording.png) | <img src="docs/screenshots/iphone-meeting.png" alt="아이폰에서 본 회의" width="300"> |

## 못 하는 것

- 한국어가 아닌 회의. 화면, 받아쓰기(`ko-KR`), 정리가 모두 한국어에 맞춰져 있습니다.
- Claude Code나 Gemini 키 없이 정리하기. 받아쓴 글, 사람 나누기, 듣기, 찾기는 그대로 됩니다.
- 시끄러운 곳. 마이크에서 먼 사람의 말이 빠지고, 옆자리 말소리가 다른 사람으로 잡힐 수 있습니다. 여럿이 겹쳐 말한 자리는 한 사람의 말로 적힙니다.
- 통화 녹음. iOS가 앱에 허용하지 않습니다.
- 기기 사이의 동기화. 아이폰의 회의가 맥으로 가고, 맥에서는 정리만 돌아옵니다.

맥 앱은 M4 맥북과 macOS 27.3에서 만들고 써 봤습니다. 인텔 맥은 지원하지 않고, macOS 26에서는 돌려 보지 않았습니다. 아이폰 앱은 주로 시뮬레이터에서 시험했고, 실제 아이폰에서 사람을 나누는 데 걸리는 시간은 재지 않았습니다.

## 녹음하기 전에

함께 있는 사람 모두에게 녹음한다고 알리고 먼저 동의를 받으세요. 앱이 대신해 줄 수 없는, 녹음하는 사람이 할 일입니다. 녹음을 시작할 때 앱에서도 알립니다.

## 소리와 글이 가는 곳

| 언제 | 무엇이 | 어디로 |
| --- | --- | --- |
| 늘 | 녹음, 받아쓴 글, 메모, 정리, 용어 사전 | 내 기기. 맥은 `~/회의노트 자료`에 회의마다 폴더 하나이고, 내 계정만 읽을 수 있습니다 |
| 처음 녹음하거나 파일을 가져오거나 내 목소리를 등록할 때 | 회의 내용은 가지 않습니다. 사람을 나누는 모델(약 120MB)을 받습니다 | huggingface.co에서 받으며, 그쪽에 IP 주소가 보입니다 |
| 처음 받아쓸 때 | 회의 내용은 가지 않습니다. macOS나 iOS가 한국어 받아쓰기 모델을 받습니다 | Apple에서 받습니다 |
| Claude Code로 정리하기를 허용했을 때(맥) | 받아쓴 글, 메모, 용어 사전, 날짜, 붙인 이름과 적은 참석자. 녹음은 보내지 않습니다 | 내 Claude Code를 거쳐 Anthropic으로 |
| Gemini 키를 넣고 허용했을 때 | 녹음에서 말소리가 있는 부분, 받아쓴 글, 메모, 용어 사전, 날짜, 붙인 이름과 적은 참석자 | 내 키로 Google로 |
| 새 버전 확인을 켜 두었을 때 하루에 한 번, "지금 확인"을 누를 때(맥) | 회의 내용은 가지 않습니다. 지금 앱의 버전을 알리고, 새 버전의 목록과 앱을 받습니다 | github.com에서 받으며, 그쪽에 IP 주소가 보입니다 |
| 아이폰에서 "맥에서 보기"를 켰을 때 | 회의 전체. 이미 녹음한 회의도 보냅니다. "이 아이폰에서만"으로 둔 것은 빼고 보냅니다 | 내 iCloud로. 맥이 받으면 지웁니다 |
| MCP 도구를 연결했을 때 | 그 도구가 찾아 읽은 회의 | 그 도구와, 그 도구가 쓰는 모델의 회사로 |

앱에는 서버, 가입, 광고, 사용 기록 수집이 없습니다. Google에는 저장하지 말라고 요청하지만, 남용을 막기 위한 기록은 남을 수 있고, 무료 키로 보낸 내용은 Google이 제품 개선에 쓸 수 있습니다. 자세한 내용은 [PRIVACY.ko.md](PRIVACY.ko.md)에 있습니다.

API 키는 키체인에 둡니다. 내 목소리는 직접 등록했을 때만 숫자로 바꿔 그 기기의 파일에 두고, 백업에서 빠지게 표시합니다.

## 맥 앱 설치하기

Apple 실리콘 맥과 macOS 26 이상이 필요합니다.

1. [Releases](https://github.com/TAEW00KIM/meeting-notes/releases/latest)에서 `.dmg`를 받아 엽니다.
2. 회의노트를 응용 프로그램 폴더로 끌어다 놓고, 거기서 엽니다. dmg 안에서 바로 열면 Claude Code에 MCP 서버로 등록할 수 없습니다. 인터넷에서 받은 앱을 열지 macOS가 한 번 묻습니다. Apple의 공증을 받은 앱입니다.
3. "예시 회의 보기"를 누르면 지어낸 회의를 열어 볼 수 있습니다.

처음 녹음할 때 macOS가 마이크 권한을 묻고, 화상회의 상대의 소리까지 녹음하려면 시스템 오디오 권한도 묻습니다.

앱이 하루에 한 번 새 버전을 확인할지 처음에 묻습니다. 새 버전이 있으면 알리고, 누르면 받아서 바꾼 뒤 다시 켭니다. 회의를 녹음하거나 정리하는 중이면 끝난 뒤에 바꿉니다. 설정 > 업데이트에서 끄거나 바로 확인할 수 있습니다. 회의와 설정은 그대로 남습니다.

0.1.0과 0.1.1에는 이 기능이 없습니다. 앱을 끄고 응용 프로그램 폴더의 앱을 새 앱으로 한 번 바꿔 넣어야 합니다. 직접 빌드한 앱도 새 버전을 확인하지 않습니다.

내려받은 앱은 아이폰 앱의 회의를 받지 못합니다. 내 개발자 계정의 iCloud가 필요해, 그렇게 쓰려면 두 앱을 직접 빌드해야 합니다.

## 맥 앱 빌드하기

같은 맥에 다음이 더 필요합니다.

- Xcode 27.3(Swift 6.4). 이 버전으로 만들었고 더 옛 버전은 확인하지 않았습니다
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

내 팀으로 서명하거나 아이폰 앱도 쓸 생각이면, 처음 빌드하기 전에 [식별자](#식별자와-팀-바꾸기)부터 정하세요.

```bash
git clone https://github.com/TAEW00KIM/meeting-notes.git
cd meeting-notes
tools/build.sh
cp -R build.noindex/Build/Products/Release/Notetaker.app /Applications/회의노트.app
open /Applications/회의노트.app
```

다시 빌드했을 때는 앱을 끄고 응용 프로그램 폴더의 옛 앱을 지운 뒤 복사하세요. 그대로 `cp`를 하면 옛 앱 안으로 들어갑니다.

개발자 계정은 없어도 됩니다. 이 맥에서만 도는 서명이라 다른 사람에게 앱을 건네지는 마세요. 다시 빌드하면 서명이 바뀌어 macOS가 마이크 권한과 저장된 키를 다시 물을 수 있습니다. 내 팀으로 서명하면 묻지 않습니다([식별자와 팀 바꾸기](#식별자와-팀-바꾸기)).

직접 빌드한 앱은 내려받은 앱과 회의 폴더를 함께 쓰고, 설정과 권한과 키는 따로 둡니다. 두 앱을 동시에 켜지 마세요. Xcode에서 바로 실행하는 Debug 앱은 메뉴 막대에만 나오는 시험용이고 iCloud가 없습니다.

## 고를 수 있는 것과 필요한 것

| | 필요한 것 | 없으면 |
| --- | --- | --- |
| 기기 안 받아쓰기 | 없음. Apple의 한국어 받아쓰기 모델을 씁니다 | 늘 됩니다 |
| 기기 안 받아쓰기 모델 하나 더(맥) | 설정 > 받아쓰기에서 602MB 내려받기 | Apple 모델을 씁니다 |
| Claude Code로 정리(맥) | `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` 가운데 한 곳에 설치하고 구독 계정으로 로그인한 [Claude Code](https://code.claude.com/docs/en/setup)(`claude auth login`). 구독 사용량을 씁니다. API 키로 한 로그인은 쓰지 않습니다. 다른 곳에 설치했으면 `ln -s "$(which claude)" ~/.local/bin/claude`로 이어 주세요 | Gemini 키가 있으면 Gemini로 정리합니다. 둘 다 없으면 받아쓰기까지만 하고, 연결하는 방법을 보여 줍니다 |
| Gemini로 받아쓰기와 정리 | 설정 > 정리에 넣는 [Gemini API 키](https://aistudio.google.com/api-keys). 요금은 내 Google 계정에 나옵니다. 허용하면 정리뿐 아니라 받아쓰기에도 써서 녹음이 전송됩니다 | 기기 안에서 받아씁니다 |

Gemini에 연결되지 않거나 Gemini가 녹음을 받지 않으면 기기 안에서 받아쓰고 그렇다고 알립니다. 정리에 실패하면 받아쓴 글은 그대로 두고 까닭을 보여 줍니다. Claude로 정리하다 실패한 회의를 Gemini로 대신 보내지는 않습니다. 정리 방법을 직접 고른 적이 없고 Claude Code의 로그인이 풀려 있으면, 그다음 회의부터는 키를 넣고 허용해 둔 Gemini를 씁니다.

Claude Code는 도구, MCP, 훅, 대화 저장을 모두 끈 채로 부르고, 도구가 하나라도 켜져 있으면 멈춥니다.

## 아이폰 앱 빌드하기

시뮬레이터에서는 `xcodegen generate`를 하고 `Notetaker.xcodeproj`를 열어 `NotetakerPhone`과 시뮬레이터를 고르고 실행합니다. 내 아이폰에서는 이렇게 합니다.

1. `cp Config/Local.sample.xcconfig Config/Local.xcconfig` 뒤에 내 식별자와 팀을 적습니다.
2. `xcodegen generate`를 하고 `Notetaker.xcodeproj`를 열어, `NotetakerPhone`과 내 아이폰을 고르고 실행합니다.

`xcodegen generate`는 Xcode 프로젝트를 새로 쓰므로, 서명 설정은 `Config/Local.xcconfig`에 두세요.

iCloud가 없어도 아이폰 앱만 따로 쓸 수 있습니다. 회의를 맥으로 보내려면 유료 개발자 계정이 필요합니다. `Config/Local.xcconfig`의 iCloud 세 줄을 풀고, 두 앱을 같은 식별자로 빌드하세요. 처음에는 Xcode에서 한 번씩 빌드해야 보관함과 프로파일이 만들어집니다(맥 앱은 Release 구성). 이 저장소로 이 길을 끝까지 해 보지는 않았습니다.

## 식별자와 팀 바꾸기

기본값은 `Config/App.xcconfig`에 있습니다. 내 값은 git에 올라가지 않는 `Config/Local.xcconfig`에 적습니다. 식별자(`APP_ID`)는 키체인, 설정, 내려받은 받아쓰기 모델, 등록한 목소리, iCloud 보관함의 이름에도 쓰이므로 한 번 정하면 바꾸지 않는 것이 좋습니다.

## 다른 도구에서 회의 읽기

설정 > 다른 도구에서 앱의 MCP 서버를 Claude Code에 등록합니다. 다른 도구에는 이 명령을 stdio 서버로 넣습니다.

```bash
/Applications/회의노트.app/Contents/MacOS/Notetaker --mcp
```

도구는 `list_meetings`, `read_meeting`, `search_meetings` 셋입니다. 읽기만 하고 포트를 열지 않으며, "이 맥에서만"으로 둔 회의는 내주지 않습니다. 회의 글에는 지시가 아니라 자료라는 표시를 붙이지만, 모델이 회의에서 나온 말에 속을 수는 있습니다. 다른 일까지 할 수 있는 도구에 연결할 때는 조심하세요.

## 시험

```bash
tools/test.sh                 # 공용 코드, 맥 앱, MCP 서버
tools/phone.sh "iPhone 17"    # 시뮬레이터의 아이폰 앱
```

가짜 서버와 만든 소리만 씁니다. 마이크, 키체인, 저장된 회의는 건드리지 않습니다. MCP 시험에는 Xcode와 함께 깔리는 `python3`를 씁니다. `tools/phone.sh`를 이름 없이 부르면 시뮬레이터 목록이 나옵니다.

## 코드

- `NotetakerKit/`: 두 앱이 함께 쓰는 것. 녹음, 받아쓰기, 사람 나누기, 정리, 저장, 회의영수증
- `App/`: 맥 앱. `App/MCP/`가 MCP 서버, `App/Updates/`가 새 버전 확인입니다
- `iPhone/`: 아이폰 앱과 잠금 화면 표시
- `docs/design.md`: 구성과 그렇게 정한 이유

## 모델과 라이브러리

| | 만든 곳 | 라이선스 |
| --- | --- | --- |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.8 | Fluid Inference | Apache 2.0 |
| [Sparkle](https://github.com/sparkle-project/Sparkle) 2.11.1, 새 버전 받기(맥) | Sparkle Project | MIT |
| [Nemotron 3 Diarization](https://huggingface.co/nvidia/Nemotron-3-Diarization), 사람 나누기 | NVIDIA, CoreML 변환 Fluid Inference | OpenMDW 1.1 |
| [speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1), 목소리 특징 | pyannote, WeSpeaker, BUT Speech@FIT, CoreML 변환 Fluid Inference | CC BY 4.0 |
| [Cohere Transcribe 2.0 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano), 골라 쓰는 받아쓰기 | Cohere, CoreML 변환 Fluid Inference | Apache 2.0 |

모델은 이 저장소에 없고, 앱이 고정해 둔 버전을 내려받습니다. 자세한 출처는 [NOTICE.md](NOTICE.md)에 있습니다.

예시 회의의 목소리는 Gemini로 만들었습니다.

## 라이선스

[MIT](LICENSE)
