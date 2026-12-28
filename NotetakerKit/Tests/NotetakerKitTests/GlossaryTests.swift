import Testing
@testable import NotetakerKit

struct GlossaryTests {
    let glossary = Glossary(text: "정하린\n# 설명 줄\nRedis = 레디스, 래디스\n\nNginx = 엔진엑스\n롤백\n웹훅\nElasticsearch = 엘라스틱서치")

    @Test func 줄마다_용어와_읽는_소리를_읽는다() {
        #expect(glossary.terms.count == 6)
        #expect(glossary.terms[1] == Glossary.Term(written: "Redis", spoken: ["레디스", "래디스"]))
    }

    @Test(arguments: [
        ("레디스를 씁니다.", "Redis를 씁니다."),
        ("안녕하세요. 정아린입니다.", "안녕하세요. 정하린입니다."),
        ("엔지 넥스에서 다시 보냅니다", "Nginx에서 다시 보냅니다"),
        ("웹국에서 지웁니다", "웹훅에서 지웁니다"),
        ("엘라스틱 서치로 찾습니다", "Elasticsearch로 찾습니다"),
        ("(레디스)", "(Redis)"),
    ])
    func 소리가_비슷한_말을_바른_표기로_바꾼다(input: String, expected: String) {
        #expect(GlossaryCorrector(glossary).correct(input).text == expected)
    }

    @Test(arguments: ["외국에서 왔습니다", "백업을 했습니다", "서비스를 엽니다", "롤백하는 데 20분", "엔진 소리가 큽니다", "정말 어린 나무", "콜백을 부릅니다", "| 웹훅", ""])
    func 다른_말은_건드리지_않는다(input: String) {
        #expect(GlossaryCorrector(glossary).correct(input).text == input)
    }

    @Test func 문장부호를_건너_낱말을_묶지_않는다() {
        #expect(GlossaryCorrector(glossary).correct("엔지, 넥스에서").text == "엔지, 넥스에서")
    }

    @Test func 사전이_비면_그대로_둔다() {
        #expect(GlossaryCorrector(Glossary()).correct("레디스").text == "레디스")
    }
}
