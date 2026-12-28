#!/usr/bin/env python3
"""가짜 Claude Code. 앱이 부르는 두 가지(auth status, -p)에 진짜와 같은 모양으로 답한다.

NOTETAKER_CLAUDE_MODE=<상황>[|<받은 것을 적을 파일>]
상황: ok, fenced(코드 표시로 감싼 답), bad(지어낸 답), signedout, apikey(구독이 아닌 로그인), expired(보낸 뒤 로그인이 풀림), limit, truncated,
garbage, silent(답 없이 죽음), hang(끝나지 않음), tools(도구가 켜진 채 시작), mcp, key(API 키로 시작), tooluse(도구를 부름), noinit
한도에 닿은 답(limit)의 모양은 문서와 다른 오류의 모양으로 만든 것이고 진짜로 받아 본 것은 아니다.
"""
import json, os, pathlib, sys, time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import fake_gemini

mode, _, log = os.environ.get("NOTETAKER_CLAUDE_MODE", "ok").partition("|")
say = lambda **line: print(json.dumps(line, ensure_ascii=False), flush=True)
arguments = sys.argv[1:]

if arguments[:2] == ["auth", "status"]:
    signed = mode != "signedout"
    print(json.dumps({"loggedIn": signed, "authMethod": "none" if not signed else "api_key" if mode == "apikey" else "claude.ai", "subscriptionType": "max" if signed and mode != "apikey" else None}, indent=2))
    sys.exit(0 if signed else 1)

text = sys.stdin.read()
if log: open(log, "a").write(json.dumps({"arguments": arguments, "input": text, "folder": os.getcwd(), "files": os.listdir("."), "environment": sorted(os.environ)}, ensure_ascii=False) + "\n")
if mode == "silent": print("error: unknown option '--tools'", file=sys.stderr); sys.exit(1)
if mode != "noinit":
    say(type="system", subtype="init", tools=["Bash", "Read"] if mode == "tools" else [], mcp_servers=[{"name": "x", "status": "connected"}] if mode == "mcp" else [], apiKeySource="ANTHROPIC_API_KEY" if mode == "key" else "none")
if mode in ("hang", "tools", "mcp", "key"): time.sleep(60)
if mode == "tooluse": say(type="assistant", message={"content": [{"type": "tool_use", "name": "Read"}]}); time.sleep(60)
if mode == "expired":
    say(type="assistant", error="authentication_failed", message={"content": [{"type": "text", "text": "Not logged in"}]})
    say(type="result", subtype="success", is_error=True, api_error_status=None, result="Not logged in · Please run /login"); sys.exit(1)
if mode == "limit":
    say(type="rate_limit_event", rate_limit_info={"status": "rejected", "resetsAt": 1798106400})
    say(type="assistant", error="rate_limit", message={"content": [{"type": "text", "text": "limit"}]})
    say(type="result", subtype="success", is_error=True, api_error_status=429, result="You've hit your limit"); sys.exit(1)
fake_gemini.mode = mode
answer = "정리하지 못했습니다" if mode == "garbage" else json.dumps(fake_gemini.summarize(text), ensure_ascii=False)
if mode == "fenced": answer = f"```json\n{answer}\n```"
say(type="assistant", message={"content": [{"type": "thinking"}]})
say(type="assistant", message={"content": [{"type": "text", "text": answer}]})
say(type="rate_limit_event", rate_limit_info={"status": "allowed", "resetsAt": 1798106400})
say(type="result", subtype="success", is_error=False, api_error_status=None, stop_reason="max_tokens" if mode == "truncated" else "end_turn", result=answer)
