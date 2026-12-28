import NotetakerKit
import SwiftUI

/// 문장들을 한 글로 흘리고, 가리킨 자리가 몇 번째 문장인지 알려 준다.
struct SentenceText: View {
    let segments: [Segment]
    var hovered: Int?
    var marked: Set<Int> = []
    var playing: Int?
    var query = ""
    let hover: (Int?) -> Void
    var tap: (Int) -> Void = { _ in }

    let places: SentencePlaces

    private struct Mark: TextAttribute { let id: Int }

    var body: some View {
        joined
            .scaledText(14, spacing: 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { proxy in
                    let pieces = remember(Self.pieces(layouts, proxy), proxy.frame(in: .global).origin)
                    ZStack(alignment: .topLeading) {
                        ForEach(pieces.indices, id: \.self) { index in
                            if let style = style(pieces[index].id) {
                                RoundedRectangle(cornerRadius: 4).fill(style)
                                    .frame(width: pieces[index].rect.width + 4, height: pieces[index].rect.height + 4)
                                    .offset(x: pieces[index].rect.minX - 2, y: pieces[index].rect.minY - 2)
                            }
                        }
                        Color.clear.contentShape(.rect).onContinuousHover { phase in
                            if case .active(let point) = phase { hover(places.id(at: point)) } else { hover(nil) }
                        }
                    }
                }
            }
            .contentShape(.rect)
            .onTapGesture { point in if let id = places.id(at: point) { tap(id) } }
    }

    private func remember(_ pieces: [(id: Int, rect: CGRect)], _ origin: CGPoint) -> [(id: Int, rect: CGRect)] {
        places.pieces = pieces
        places.origin = origin
        return pieces
    }

    private var joined: Text {
        segments.enumerated().reduce(Text(verbatim: "")) { text, item in
            let sentence = Text(highlighted(item.element.text)).customAttribute(Mark(id: item.element.id))
            return item.offset == 0 ? sentence : Text("\(text) \(sentence)")
        }
    }

    private func style(_ id: Int) -> AnyShapeStyle? {
        if marked.contains(id) { AnyShapeStyle(Color.brand.opacity(0.16)) }
        else if playing == id { AnyShapeStyle(.quaternary) }
        else if hovered == id { AnyShapeStyle(.quaternary.opacity(0.6)) }
        else { nil }
    }

    private static func pieces(_ layouts: Text.LayoutKey.Value, _ proxy: GeometryProxy) -> [(id: Int, rect: CGRect)] {
        layouts.flatMap { item in
            let origin = proxy[item.origin]
            return item.layout.flatMap { line in
                // 한 줄에서 같은 문장의 토막은 하나로 합친다
                line.reduce(into: [(id: Int, rect: CGRect)]()) { result, run in
                    guard let id = run[Mark.self]?.id else { return }
                    let rect = run.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                    if result.last?.id == id { result[result.count - 1].rect = result[result.count - 1].rect.union(rect) } else { result.append((id, rect)) }
                }
            }
        }
    }

    private func highlighted(_ sentence: String) -> AttributedString {
        var text = AttributedString(sentence)
        guard !query.isEmpty, let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else { return text }
        text[range].backgroundColor = .yellow.opacity(0.45)
        return text
    }
}

/// 마지막으로 그린 글에서 문장마다의 자리. 그릴 때 채우고 눌렀을 때 읽는다.
@MainActor
final class SentencePlaces {
    fileprivate var pieces: [(id: Int, rect: CGRect)] = []
    /// 창 안에서 이 글의 왼쪽 위
    fileprivate var origin = CGPoint.zero

    fileprivate func id(at point: CGPoint) -> Int? { pieces.first { $0.rect.insetBy(dx: -3, dy: -4).contains(point) }?.id }

    /// 메뉴를 연 자리의 문장. 뒤에 있던 창을 바로 오른쪽 클릭하면 가리킴 알림이 오지 않아, 누른 자리로 찾는다.
    var clicked: Int? { id(at: CGPoint(x: MenuClick.point.x - origin.x, y: MenuClick.point.y - origin.y)) }
}

/// 메뉴를 열려고 누른 자리(창 왼쪽 위에서)
@MainActor
enum MenuClick {
    static var point = CGPoint.zero
    private static var monitor: Any?

    static func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control), let view = event.window?.contentView {
                point = CGPoint(x: event.locationInWindow.x, y: view.frame.height - event.locationInWindow.y)
            }
            return event
        }
    }
}
