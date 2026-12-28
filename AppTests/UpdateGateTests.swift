import Foundation
import Testing

/// 하던 일이 있으면 새 버전으로 바꾸는 것을 미루는지 본다.
@MainActor
struct UpdateGateTests {
    private final class Work { var isBusy: Bool; var installs = 0; init(_ isBusy: Bool) { self.isBusy = isBusy } }

    private func gate(_ work: Work) -> UpdateGate { UpdateGate(rest: .milliseconds(300)) { work.isBusy } }

    @Test func 하던_일이_없으면_미루지_않는다() {
        let work = Work(false), gate = gate(work)
        #expect(!gate.postpone { work.installs += 1 })
        #expect(!gate.isWaiting && work.installs == 0)
    }

    @Test func 일이_끝난_뒤에_한_번만_바꾼다() async throws {
        let work = Work(true), gate = gate(work)
        #expect(gate.postpone { work.installs += 1 })
        try await Task.sleep(for: .seconds(1))
        #expect(gate.isWaiting && work.installs == 0)
        work.isBusy = false
        try await Task.sleep(for: .seconds(2))
        #expect(!gate.isWaiting && work.installs == 1)
    }

    @Test func 쉬는_동안_일이_잠깐이라도_있었으면_처음부터_다시_센다() async throws {
        let work = Work(true), gate = UpdateGate(rest: .seconds(1)) { work.isBusy }
        #expect(gate.postpone { work.installs += 1 })
        work.isBusy = false
        try await Task.sleep(for: .milliseconds(400))
        work.isBusy = true
        try await Task.sleep(for: .milliseconds(400))
        work.isBusy = false
        try await Task.sleep(for: .milliseconds(500))
        #expect(gate.isWaiting && work.installs == 0)
        try await Task.sleep(for: .seconds(2))
        #expect(!gate.isWaiting && work.installs == 1)
    }

    @Test func 녹음과_받아쓰기_사이에_잠깐_빈_때에는_바꾸지_않는다() async throws {
        let work = Work(true), gate = UpdateGate(rest: .seconds(1)) { work.isBusy }
        #expect(gate.postpone { work.installs += 1 })
        work.isBusy = false
        try await Task.sleep(for: .milliseconds(700))
        work.isBusy = true
        try await Task.sleep(for: .seconds(1))
        #expect(gate.isWaiting && work.installs == 0)
    }
}
