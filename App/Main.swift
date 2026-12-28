/// `--mcp`로 부르면 화면 없이 회의를 읽어 주는 서버만 돈다. 그 밖에는 보통 앱이다.
@main
enum Main {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--mcp" { MeetingServer.run() }
        NotetakerApp.main()
    }
}
