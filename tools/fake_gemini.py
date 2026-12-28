#!/usr/bin/env python3
"""가짜 Gemini 서버. generateContent와 같은 모양으로 답한다. 정리의 질은 시험하지 못하고 앱의 처리만 시험한다.

fake_gemini.py [포트] [상황] [답을 늦출 초]
상황: ok, bad(없는 번호와 지어낸 담당, 기한을 섞는다), truncated, blocked, badkey, busy(두 번 429 뒤에 정상), down(계속 503), skips(첫 받아쓰기에서 뒤의 절반을 건너뛴다)
"""
import json, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# fake_claude.py가 summarize만 가져다 쓸 때는 인자를 읽지 않는다
own = sys.argv if __name__ == "__main__" else []
port = int(own[1]) if len(own) > 1 else 8099
mode = own[2] if len(own) > 2 else "ok"
lag = float(own[3]) if len(own) > 3 else 0
calls = 0
uploaded = 0
skipped = False


def summarize(prompt):
    rows = [(int(n), who.strip(), text) for n, who, text in re.findall(r"^\[(\d+)\] \d[\d:]*( [^:]+)?: (.*)$", prompt, re.M)]
    def find(*words):
        return next((r for r in rows if all(w in r[2] for w in words)), None)
    def point(row, text): return {"text": text, "sources": [row[0]]}
    decisions, actions = [], []
    for words, text in [(("응답 시간", "정하"), "예약 조회 응답 시간 목표는 200밀리초 아래로 함"), (("응답시간", "목표"), "예약 조회 응답 시간 목표는 200밀리초 아래로 함"),
                        (("1월 13일", "확정"), "배포는 1월 13일 수요일 오전 10시에 함"), (("문자열", "내려", "정하"), "날짜는 서버에서 한국 시간 문자열로 내려줌")]:
        row = find(*words)
        if row and all(d["text"] != text for d in decisions): decisions.append(point(row, text))
    for words, text, owner, due in [(("금요일까지",), "예약 조회 쿼리 수정과 Redis 적용", True, "금요일까지"), (("화요일까지",), "브라우저에서 직접 눌러 보는 시험", True, "다음 주 화요일까지"), (("올리겠습니다",), "아이콘 파일 정리", True, "이번 주 금요일까지"),
                                    (("맡을게요",), "토큰 만료 때 화면이 하얗게 나오는 문제 수정", True, None), (("안내문",), "고객센터 안내문 작성", False, None),
                                    (("테스트 서버", "오늘"), "쓰지 않는 테스트 서버 끄기", False, "오늘")]:
        row = find(*words)
        if row: actions.append({**point(row, text), "owner": (row[1] or None) if owner else None, "due": due})
    size = max(1, len(rows) // 4)
    names = ["예약 조회 속도", "프론트엔드", "배포와 되돌리기", "로그인과 비용"]
    topics = [{"title": names[i], "points": [point(r, r[2]) for r in rows[i * size:(i + 1) * size] if len(r[2]) > 15][:5]} for i in range(4)]
    result = {"title": "예약 서비스 배포 준비", "overview": [point(rows[0], "예약 서비스의 다음 배포 일정과 남은 문제를 정리함")] + decisions[:2],
              "decisions": decisions, "actions": actions, "topics": [t for t in topics if t["points"]]}
    asked = re.search(r"^참석자\(.*?\): (.*)$", prompt, re.M)
    if asked:  # 자기 이름을 말한 줄만 근거로 삼는다
        people = [(name, find(name + "입니다")) for name in asked[1].split(", ")]
        result["names"] = [{"speaker": row[1], "name": name, "sources": [row[0]]} for name, row in people if row]
    if mode == "bad":
        if asked: result["names"] = [{"speaker": rows[0][1], "name": "홍길동", "sources": [rows[0][0]]}, {"speaker": "화자 9", "name": asked[1].split(", ")[0], "sources": [99999]}]
        result["decisions"].append({"text": "원문에 없는 결정", "sources": [99999]})
        result["actions"].append({"text": "지어낸 담당과 기한", "owner": "홍길동", "due": "내년 3월까지", "sources": [rows[0][0]]})
    return result


class Handler(BaseHTTPRequestHandler):
    def reply(self, code, body):
        data = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(data)))
        self.end_headers(); self.wfile.write(data)

    def fail(self, code, status, message, reason):
        self.reply(code, {"error": {"code": code, "message": message, "status": status, "details": [{"@type": "type.googleapis.com/google.rpc.ErrorInfo", "reason": reason}]}})

    # 받아쓰기: 올리기, 받아쓰기, 지우기. 무엇이 왔는지 표준 오류로 센다
    def do_GET(self): self.reply(200, {"name": "files/fake", "uri": "fake", "state": "ACTIVE"})

    def do_DELETE(self):
        print("지움", self.path, file=sys.stderr, flush=True); self.reply(200, {})

    def listen(self):
        global uploaded, skipped
        size = int(self.headers.get("Content-Length") or 0)
        if self.path.endswith("/files"):
            self.rfile.read(size); self.send_response(200); self.send_header("x-goog-upload-url", f"http://127.0.0.1:{port}/put"); self.send_header("Content-Length", "2"); self.end_headers(); return self.wfile.write(b"{}")
        if self.path == "/put":
            uploaded = size; self.rfile.read(size); print("올림", size, file=sys.stderr, flush=True); return self.reply(200, {"file": {"name": "files/fake", "uri": "fake", "state": "ACTIVE"}})
        body = json.loads(self.rfile.read(size)); assert body["store"] is False and body["model"] == "gemini-transcribe-1"
        print("받아쓰기", "파일" if "uri" in body["input"][0] else "바로", file=sys.stderr, flush=True); time.sleep(lag)
        if mode == "badkey": return self.fail(400, "INVALID_ARGUMENT", "API key not valid.", "API_KEY_INVALID")
        if mode == "nocredit": return self.fail(402, "FAILED_PRECONDITION", "Prepaid credits are depleted.", "X")
        if mode == "down" or (mode == "busy" and calls <= 2): return self.fail(429, "RESOURCE_EXHAUSTED", "Too many requests.", "RATE_LIMIT_EXCEEDED")
        # 답하지 않은 말소리가 남으면 앱이 그 자리를 다시 묻는다. 소리 길이(48kbps)만큼 다 답한다
        data = body["input"][0].get("data"); seconds = (len(data) * 3 / 4 if data else uploaded) / 6000
        words = "가짜 서버가 받아쓴 글입니다. 이 글이 보이면 Gemini 결과가 쓰인 것입니다.".split()
        if mode == "skips" and not skipped: skipped, seconds = True, seconds / 2
        while 1 + 0.9 * len(words) < seconds: words += f"{len(words)}번째 낱말부터 이어지는 가짜 문장입니다.".split()
        text, marks, at = "", [], 1.0
        for word in words:
            start = len(text.encode()); text += word + " "; marks.append({"type": "word_info", "text": word, "start_index": start, "end_index": start + len(word.encode()), "start_offset": f"{at:.3f}s", "end_offset": f"{at + .3:.3f}s"}); at += 0.9
        self.reply(200, {"status": "incomplete" if mode == "truncated" else "completed", "steps": [{"type": "model_output", "content": [{"type": "text", "text": text, "annotations": marks}]}]})

    def do_POST(self):
        global calls
        calls += 1
        if self.path.endswith("/files") or self.path == "/put" or self.path.endswith("/interactions"): return self.listen()
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        stream = ":streamGenerateContent?alt=sse" in self.path
        if not stream: print("정리", file=sys.stderr, flush=True); time.sleep(lag)
        if not self.headers.get("x-goog-api-key") or not (stream or self.path.endswith(":generateContent")): return self.fail(403, "PERMISSION_DENIED", "Permission denied on the service.", "X")
        if mode == "badkey": return self.fail(400, "INVALID_ARGUMENT", "API key not valid. Please pass a valid API key.", "API_KEY_INVALID")
        if mode == "down" or (mode == "busy" and calls <= 2): return self.fail(429 if mode == "busy" else 503, "RESOURCE_EXHAUSTED", "Too many requests.", "RATE_LIMIT_EXCEEDED")
        if mode == "blocked": return self.reply(200, {"promptFeedback": {"blockReason": "SAFETY"}})
        assert body["generationConfig"]["responseMimeType"] == "application/json" and "responseJsonSchema" in body["generationConfig"]
        text = json.dumps(summarize(body["contents"][0]["parts"][0]["text"]), ensure_ascii=False)
        reason = "STOP"
        if mode == "truncated": text, reason = text[: len(text) // 2], "MAX_TOKENS"
        if stream: return self.drip(text, reason)
        self.reply(200, {"candidates": [{"content": {"role": "model", "parts": [{"text": text}]}, "finishReason": reason}], "usageMetadata": {"totalTokenCount": len(text)}})

    # 아이폰판은 정리를 나눠 받는다. 늦출 초를 주면 그 시간 동안 조금씩 보낸다
    def drip(self, text, reason):
        print("정리 나눠 보내기", file=sys.stderr, flush=True)
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
        size = len(text) // 8 + 1
        for i in range(0, len(text), size):
            self.wfile.write(("data: " + json.dumps({"candidates": [{"content": {"parts": [{"text": text[i:i + size]}]}}]}, ensure_ascii=False) + "\r\n\r\n").encode()); self.wfile.flush(); time.sleep(lag / 8)
        self.wfile.write(("data: " + json.dumps({"candidates": [{"content": {"parts": [{"text": ""}]}, "finishReason": reason}]}) + "\r\n\r\n").encode())

    def log_message(self, *args): pass


if __name__ == "__main__": ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
