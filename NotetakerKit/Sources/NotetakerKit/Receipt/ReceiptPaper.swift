import CoreTransferable
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// 감열지에 찍은 영수증 한 장. 화면과 저장하는 그림이 같은 그림을 쓴다.
@MainActor
struct ReceiptPaper {
    static let width = 320.0
    private static let scale = 3.0

    let image: CGImage
    let height: Double
    /// 줄마다 거기까지 나온 종이의 길이
    let stops: [Double]

    init?(_ lines: [ReceiptLine], seed: UInt64) {
        var end = 0.0
        stops = lines.map { end += $0.height; return end }
        height = end
        guard let image = Self.render(ReceiptInk(lines: lines, height: end, seed: seed).frame(width: Self.width, height: end)) else { return nil }
        self.image = image
    }

    var view: Image { Image(decorative: image, scale: Self.scale) }

    /// 내보낼 그림(PNG). 만든 때나 회의 제목 같은 정보는 담지 않는다.
    func picture() -> Data? {
        let framed = view.shadow(color: Color(red: 0, green: 0.12, blue: 0.08, opacity: 0.45), radius: 10, y: 6).padding(34).background(Color(red: 0.055, green: 0.416, blue: 0.294))
        let data = NSMutableData()
        guard let image = Self.render(framed), let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, nil)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    private static func render(_ view: some View) -> CGImage? {
        // 종이는 어두운 화면에서도 종이색이다
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large))
        renderer.scale = scale
        return renderer.cgImage
    }
}

/// 공유하고 저장하는 그림. 파일 이름에 회의 제목을 쓰지 않는다.
struct ReceiptPicture: Transferable {
    static let name = "회의영수증"
    let png: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }.suggestedFileName("\(name).png")
    }
}

/// 톱니로 뜯긴 종이와 닳은 헤드 자국이 남은 글씨
private struct ReceiptInk: View {
    let lines: [ReceiptLine]
    let height: Double
    let seed: UInt64
    private static let margin = 18.0

    var body: some View {
        Canvas { context, size in
            var random = Noise(state: seed)
            context.clip(to: edge(size, &random))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(red: 0.984, green: 0.98, blue: 0.961))
            let shade = { (opacity: Double) in Color(red: 0.235, green: 0.235, blue: 0.196, opacity: opacity) }
            let fold = Gradient(stops: [.init(color: shade(0.10), location: 0), .init(color: shade(0), location: 0.06), .init(color: shade(0), location: 0.62), .init(color: shade(0.045), location: 0.9), .init(color: shade(0.12), location: 1)])
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(fold, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            for _ in 0..<Int(size.height * 7) {
                let grain = random.next() > 0.5 ? Color(red: 0.35, green: 0.33, blue: 0.27, opacity: 0.05) : Color.white.opacity(0.5)
                context.fill(Path(CGRect(x: random.next() * size.width, y: random.next() * size.height, width: 0.7 + random.next(), height: 0.5)), with: .color(grain))
            }
            context.drawLayer { ink in
                var y = 0.0
                for line in lines {
                    draw(line, in: ink, from: y, size.width, &random)
                    y += line.height
                }
                ink.blendMode = .destinationOut
                ink.fill(Path(CGRect(x: size.width * 0.27, y: 0, width: 0.7, height: size.height)), with: .color(.black.opacity(0.5)))
                ink.fill(Path(CGRect(x: size.width * 0.71, y: 0, width: 1, height: size.height)), with: .color(.black.opacity(0.3)))
                for y in stride(from: 0, to: size.height, by: 3) { ink.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 3)), with: .color(.black.opacity(random.next() * 0.17))) }
            }
        }
    }

    private static let color = Color(red: 0.153, green: 0.149, blue: 0.173)

    private func draw(_ line: ReceiptLine, in context: GraphicsContext, from y: Double, _ width: Double, _ random: inout Noise) {
        let middle = y + line.height / 2, right = width - Self.margin
        func put(_ text: String, _ size: Double, _ x: Double, _ anchor: UnitPoint) {
            context.draw(Text(text).font(.system(size: size, weight: line.isBold ? .bold : .medium, design: .monospaced)).foregroundStyle(Self.color), at: CGPoint(x: x, y: middle), anchor: anchor)
        }
        switch line.kind {
        case .row(let name, let count, let value):
            put(name, 15, Self.margin, .leading)
            if !count.isEmpty { put(count, 15, Self.margin + 178, .trailing) }
            if !value.isEmpty { put(value, 15, right, .trailing) }
        case .center(let text): put(text, 14.5, width / 2, .center)
        case .big(let text, let isTrailing): put(text, 31, isTrailing ? right : width / 2, isTrailing ? .trailing : .center)
        case .rule(let mark):
            // 글꼴에 따라 폭이 달라지지 않게 선으로 그린다
            for offset in mark == "=" ? [-2.0, 2.0] : [0.0] {
                var path = Path()
                path.move(to: CGPoint(x: Self.margin, y: middle + offset))
                path.addLine(to: CGPoint(x: right, y: middle + offset))
                context.stroke(path, with: .color(Self.color), style: StrokeStyle(lineWidth: 1.2, dash: mark == "=" ? [8, 0.8] : [5.6, 2.2]))
            }
        case .bars:
            var x = 52.0
            while x < width - 52 {
                let bar = 1 + (random.next() * 3).rounded(.down)
                context.fill(Path(CGRect(x: x, y: y + 6, width: bar, height: line.height - 14)), with: .color(Self.color))
                x += bar + 1 + (random.next() * 3).rounded(.down)
            }
        case .gap: break
        }
    }

    private func edge(_ size: CGSize, _ random: inout Noise) -> Path {
        let teeth = 46
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 5))
        for index in 0...teeth { path.addLine(to: CGPoint(x: Double(index) * size.width / Double(teeth), y: index % 2 == 1 ? 5 : random.next() * 1.6)) }
        for index in (0...teeth).reversed() { path.addLine(to: CGPoint(x: Double(index) * size.width / Double(teeth), y: size.height - (index % 2 == 1 ? 5 : random.next() * 1.6))) }
        path.closeSubpath()
        return path
    }

    /// 같은 영수증은 언제 그려도 같은 무늬가 나오게 한다
    private struct Noise {
        var state: UInt64

        mutating func next() -> Double {
            state = (state &* 16807 &+ 13) % 2_147_483_647
            return Double(state) / 2_147_483_647
        }
    }
}
