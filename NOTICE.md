# 함께 쓰는 것

## FluidAudio 0.18.8
- https://github.com/FluidInference/FluidAudio (커밋 7e73ea3099706a21cf06e478c4440d1e9cdd0830)
- Apache License 2.0
- 화자 구분(`Diarizer`)과 Cohere 받아쓰기를 쓴다.

## Sparkle 2.11.1 (맥 앱)
- https://github.com/sparkle-project/Sparkle (커밋 7653e0fd5fedeac1951de8059ca891396f8b808c)
- MIT License. Copyright (c) 2006-2013 Andy Matuschak, 2009-2013 Elgato Systems GmbH, 2011-2014 Kornel Lesiński, 2015-2017 Mayur Pawashe, 2014 C.W. Betts, 2014 Petroules Corporation, 2014 Big Nerd Ranch. 전문과 함께 든 코드의 라이선스는 앱 안의 `Sparkle-LICENSE.txt`에 있다.
- 새 버전을 확인하고 받아서 바꾸는 데 쓴다. 맥 앱 안에 들어 있다. 한국어 문구는 이 저장소의 `Config/Sparkle.ko.strings`로 바꿨다.

## 화자 구분 모델 (NVIDIA Nemotron 3 Diarization)
- 원본: nvidia/Nemotron-3-Diarization, https://huggingface.co/nvidia/Nemotron-3-Diarization
- CoreML 변환본: FluidInference/nemotron-3-diarization-coreml, 커밋 25a90f97f254428d4b30374b76af9c74fdee8327의 `split/Nemotron3Diarizer_c128_split_w8a8`
- 만든 곳: NVIDIA(모델), Fluid Inference(CoreML 변환)
- OpenMDW-1.1 (https://openmdw.ai/license/1-1/, 2026-12-23 확인). 제한 없이 쓸 수 있고, 모델 파일을 배포할 때는 조건문과 출처 표시를 함께 두어야 한다. 이 앱은 파일을 배포하지 않고 바꾸지 않은 채 쓴다.
- 앱이나 저장소에 넣지 않는다. 첫 녹음 때 huggingface.co에서 내려받아 `~/Library/Application Support/FluidAudio`에 둔다(95MB).

## 목소리 특징 모델 (pyannote speaker-diarization-community-1)
- 원본: pyannote/speaker-diarization-community-1, https://huggingface.co/pyannote/speaker-diarization-community-1
- CoreML 변환본: FluidInference/speaker-diarization-coreml, 커밋 df2625ac79a7ac6b65ad868fee6d80f320da4232
- 만든 곳: pyannote(분할, 파이프라인), WeSpeaker(목소리 임베딩), BUT Speech@FIT(PLDA), Fluid Inference(CoreML 변환)
- Creative Commons Attribution 4.0 (https://creativecommons.org/licenses/by/4.0/). 원본 PyTorch 모델을 Fluid Inference가 CoreML로 바꾼 것이고, 이 앱은 그 파일을 바꾸지 않고 쓴다.
- 논문: Plaquet and Bredin, "Powerset multi-class cross entropy loss for neural speaker diarization" (Interspeech 2023). 나머지 인용은 변환본 저장소의 README.md
- 같은 저장소의 예전 파일(`pyannote_segmentation`, `wespeaker*`)은 라이선스 범위가 확인되지 않아 쓰지 않는다.
- 앱이나 저장소에 넣지 않는다. 첫 녹음 때 huggingface.co에서 내려받아 `~/Library/Application Support/FluidAudio`에 둔다(22MB).

## 기기 안 받아쓰기 모델 (Cohere Transcribe 2.0 Nano)
- 원본: CohereLabs/cohere-transcribe-2.0-nano, https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano
- CoreML 변환본: FluidInference/cohere-transcribe-2.0-nano-coreml, 커밋 e7abe35295a4d6e7cea3d8c81655f7223f10b31f의 `q8/`
- 만든 곳: Cohere와 Cohere Labs(모델), Fluid Inference(CoreML 변환)
- Apache License 2.0(두 저장소의 모델 문서에서 2026-12-22 확인). 파일을 바꾸지 않고 쓴다.
- 앱이나 저장소에 넣지 않는다. 설정에서 "내려받기"를 누르면 huggingface.co에서 받아 해시를 확인한 뒤 `~/Library/Application Support/<앱 식별자>/models`에 둔다(602MB).

## 시험에만 쓴 소리 (앱에도 저장소에도 넣지 않는다)
시끄러운 곳의 가짜 회의를 만들어 기준값을 정할 때 썼다. 사용 조건은 2026-12-23에 배포 페이지에서 확인했다.
- Zeroth-Korean(사람 목소리 낭독): https://huggingface.co/datasets/Bingsu/zeroth-korean, CC BY 4.0
- Zeroth-Korean의 화자 번호가 있는 묶음: https://huggingface.co/datasets/kresnik/zeroth_korean. 이 페이지에는 사용 조건이 적혀 있지 않아 원본(OpenSLR 40)의 CC BY 4.0을 따른다
- AMI Meeting Corpus(실제 회의 여섯 건과 낱말 시각): https://groups.inf.ed.ac.uk/ami/corpus/, CC BY 4.0
- FLEURS ko_kr(옆자리 말): https://huggingface.co/datasets/google/fleurs, CC BY 4.0
- DEMAND(식당 PRESTO, 카페테리아 PCAFETER, 지하철 TMETRO, 도로 STRAFFIC): https://zenodo.org/records/1227121. 페이지의 표시는 CC BY 4.0, 설명 글은 CC BY-SA 3.0이라 더 엄한 쪽으로 본다
- MS-SNSD의 에어컨 소리: https://github.com/microsoft/MS-SNSD, README에 Freesound의 CC0만 골랐다고 적혀 있다
- 방 울림은 pyroomacoustics(MIT)로 계산했다
- 견줘 보고 쓰지 않은 모델: Silero VAD(MIT), LocalVQE(Apache-2.0)의 CoreML 변환본(FluidInference), Sortformer(CC BY 4.0)와 LS-EEND(MIT)의 변환본
