# Privacy Policy for 회의노트 (Meeting Notes)
회의노트 is an iPhone and Mac app that records, transcribes and summarizes meetings. Its source is public, and this page describes what that source does, whether you downloaded the app or built it yourself. If you change the source and give the app to others, change this page too.
## The developer receives nothing
The app has no account, no developer server, no advertising and no analytics. The developer cannot receive or see your recordings, transcripts, notes, summaries, glossary or API key.
## What is stored on your device
- Recordings, transcripts, notes, summaries, speaker names, the attendee names you type and the glossary are stored inside the app on iPhone, and in the "회의노트 자료" folder of your home folder on Mac. If you use iCloud Backup or Time Machine, they are included in those backups.
- Your Gemini API key is stored only in the keychain of the device you typed it on.
- Telling speakers apart happens on the device. The voice characteristics extracted for this are used only while speakers are being separated and are not saved. The only exception is your own voice, described next.
- Characteristics of your own voice: saved only if you turn on "회의에서 나를 먼저 찾기" (find me first in meetings) in Settings and enroll your voice yourself, and only on the device where you enrolled it. This is off by default. What is saved is a set of numbers used to compare voices, not audio. The audio you read aloud to enroll is discarded once those numbers are extracted. They are not sent to iCloud, Google or Anthropic, and the file is marked to be left out of iCloud Backup and Time Machine.
## What is sent, only after you allow it
For each of the three destinations below, the app first shows what is sent and where, and sends it only after you allow it. If you do not allow it, you can still record and transcribe on the device. Meetings marked "이 아이폰에서만" (this iPhone only) or "이 맥에서만" (this Mac only) never have their recording or text sent anywhere. If you mark a meeting this way after it reached your Mac, only the meeting's ID is placed in your own iCloud so that the copy on your Mac is blocked too.
- Google (Gemini API): if you enter your own API key and allow it, the parts of the recording that contain speech, the transcript, your notes, the glossary, the meeting date, the names you gave speakers and the attendee names you typed are sent for transcription and summarizing. The app asks Google not to store the requests, but logs for detecting abuse may be kept under Google's terms. Google may use content sent with an unpaid key to improve its products.
- Anthropic (Claude Code, Mac only): if you allow summarizing with the Claude Code you are signed in to on your Mac, the transcript, your notes, the glossary, the meeting date, speaker names and attendee names are sent. The recording is not sent. Retention and use for model training follow your Claude account settings.
- Apple (iCloud, from iPhone to Mac): if you turn on "맥에서 보기" (show on Mac), the recording, transcript, notes, summary, meeting title and date, speaker names and attendee names are placed in the app's container in your own iCloud. They are removed once the Mac app has received them. If your Mac summarizes with Claude Code, the Mac sends the transcript to Anthropic and returns only the summary through iCloud.
If you let Claude Code or another tool on your Mac look up meetings, the text it reads goes to the company that makes that tool. This is off by default and is switched on or off in the Mac app under Settings > "다른 도구" (Other tools).
## Connections that carry no meeting content
- huggingface.co: the app downloads the model that separates speakers and, if you choose it on Mac, a transcription model. No meeting content is sent, but that site can see your IP address.
- Apple: iOS and macOS download the Korean speech model.
- github.com: if update checks are on in the downloaded Mac app, it asks once a day, or when you click "지금 확인" (check now), whether there is a new version, and downloads it when you click. GitHub sees your IP address and the version you have. The app asks at first, and you can change it in Settings > 업데이트 (updates). An app you built yourself does not ask.
## Deleting data and withdrawing permission
Deleting a meeting moves it to the Trash on Mac, or to "최근 삭제" (Recently Deleted) on iPhone, where it is erased after 30 days or whenever you choose. To delete your enrolled voice at once, choose "등록한 목소리 지우기" (delete enrolled voice) in Settings. Turning the feature off without deleting keeps the saved characteristics. On Mac the file remains even if you remove the app, so delete it in Settings first. You can withdraw permission at any time in Settings under "보내는 곳" (Where data goes); nothing new is sent afterwards. To delete content already sent to Google or Anthropic, use that company's account settings or support.
## Consent of other people
Recordings contain what other people say. The person recording is responsible for telling them and getting their consent beforehand.
## Children
The app is not made for children. It does not ask for age or knowingly gather information about children.
## Changes
If what is sent or who receives it changes, this policy will be updated, and the app will ask again before sending to a new destination.
