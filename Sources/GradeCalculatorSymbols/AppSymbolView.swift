import SwiftUI
import SFGiant
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

public enum AppSymbols {
    /// Toàn bộ 116 tên biểu tượng SF Giant được tuyển chọn cho giao diện, liên kết và môn học.
    public static let sfGiantSymbolNames: Set<String> = [
        // Nhóm 1: Giao diện ứng dụng & Điều hướng (16)
        "logo.notion",
        "calendar.weekly",
        "calendar.range",
        "chart.gantt",
        "spiralbound.book.tabs",
        "book.and.pencil",
        "globe.and.book",
        "bars.progress",
        "person.and.board",
        "doc.person",
        "checkmark.2",
        "link.broken",
        "a.z.arrow.trianglehead.down",
        "z.a.arrow.trianglehead.down",
        "9.1.arrow.trianglehead.down",
        "1.9.arrow.trianglehead.down",

        // Nhóm 2: Liên kết tài nguyên trong Sổ tay (8)
        "logo.github",
        "logo.gitlab",
        "logo.figma",
        "logo.discord",
        "logo.slack",
        "logo.youtube",
        "logo.openai",
        "logo.claude",

        // Nhóm 3: Môn học CNTT & Kỹ thuật (20)
        "circuitboard",
        "network.nodes",
        "hexagon.connections",
        "square.3.hierarchy",
        "circle.2.hierarchy",
        "folder.3.hierarchy",
        "branch",
        "point.3.branch.split",
        "binary",
        "brackets",
        "gpu",
        "cube.hologram",
        "ai.brain",
        "brain.half.circuit",
        "cpu.and.hierarchy",
        "brickwall.flame",
        "key.and.binary",
        "webhook",
        "list.tree",
        "artboard",

        // Nhóm 4: Môn học Toán học & Khoa học (16)
        "equation.on.board",
        "matrix",
        "x.squared",
        "x.brackets",
        "abacus",
        "parabola.and.axis",
        "axis.2d",
        "approximatelyequal",
        "chart.histogram",
        "chart.bar.and.line",
        "chart.bubble",
        "chart.radar",
        "microscope",
        "dna",
        "molecule",
        "prism.light",

        // Nhóm 5: Kinh doanh, Luật, Chính trị & Xã hội (12)
        "gavel",
        "building.shield",
        "university",
        "coins.stacked",
        "banknote.arrow.trianglehead.left.arrow.trianglehead.right",
        "factory",
        "handshake",
        "piggybank",
        "safe",
        "lectern",
        "person.2.hierarchy",
        "certificate",

        // Nhóm 6: Ngôn ngữ, Sáng tạo, Học tập & Thể chất (12)
        "book.and.wifi",
        "book.closed.aged",
        "quill",
        "character.wen.text.justify",
        "book.eyeglasses",
        "bookshelf",
        "pen.fountain",
        "beziercurve.mirror",
        "shuttlecock",
        "paddle.tabletennis",
        "basketball.hoop",
        "podium.star",

        // Nhóm 7: Chuyên ngành FIT.HTTT bổ sung theo CTĐT (16)
        "blueprint",
        "doc.2.tree",
        "coffeebeans",
        "chevron.left.forwardslash.chevron.right.head.profile",
        "camera.movie",
        "waveform.and.text",
        "tower.transmission",
        "cube.connected",
        "pickaxe",
        "chart.network",
        "tablecells.split",
        "key.security",
        "hand.point.up.and.arrow.left.and.right",
        "photo.square.stack",
        "squareshape.controlhandles",
        "cpu.brain",

        // Nhóm 8: Học máy, Dự án, Khởi nghiệp & Đại cương CTĐT (16)
        "brain.half.circuit.connected",
        "chart.dots.and.line.axis",
        "chart.gantt.axis",
        "spaceship.and.lines.vertical",
        "seedling",
        "exclamationmark.lightbulb",
        "telescope",
        "book.closed.tabs",
        "shirt.tie",
        "chair.office",
        "torch",
        "star.banner",
        "mat.rolled",
        "jumprope",
        "figure.flying",
        "tapemeasure"
    ]

    @MainActor
    private static var didRegister = false

    /// Đăng ký bundle tài nguyên và toàn bộ 116 biểu tượng SF Giant với trình biên dịch `SFGiantBaker`.
    @MainActor
    public static func register() {
        guard !didRegister else { return }
        didRegister = true
        SFGiant.bakedBundles.append(.module)

        // Nhóm 1 & 2 (UI + Links)
        SFGiant.include(
            .logo.notion,
            .calendar.weekly,
            .calendar.range,
            .chart.gantt,
            .spiralbound.book.tabs,
            .book.and.pencil,
            .globe.and.book,
            .bars.progress,
            .person.and.board,
            .doc.person,
            .checkmark._2,
            .link.broken,
            .a.z.arrow.trianglehead.down,
            .z.a.arrow.trianglehead.down,
            ._9._1.arrow.trianglehead.down,
            ._1._9.arrow.trianglehead.down,
            .logo.github,
            .logo.gitlab,
            .logo.figma,
            .logo.discord,
            .logo.slack,
            .logo.youtube,
            .logo.openai,
            .logo.claude
        )

        // Nhóm 3 & 4 (Tech + Math/Science)
        SFGiant.include(
            .circuitboard,
            .network.nodes,
            .hexagon.connections,
            .square._3.hierarchy,
            .circle._2.hierarchy,
            .folder._3.hierarchy,
            .branch,
            .point._3.branch.split,
            .binary,
            .brackets,
            .gpu,
            .cube.hologram,
            .ai.brain,
            .brain.half.circuit,
            .cpu.and.hierarchy,
            .brickwall.flame,
            .key.and.binary,
            .webhook,
            .list.tree,
            .artboard,
            .equation.on.board,
            .matrix,
            .x.squared,
            .x.brackets,
            .abacus,
            .parabola.and.axis,
            .axis._2d,
            .approximatelyequal,
            .chart.histogram,
            .chart.bar.and.line,
            .chart.bubble,
            .chart.radar,
            .microscope,
            .dna,
            .molecule,
            .prism.light
        )

        // Nhóm 5 & 6 (Business/Law + Language/Sports)
        SFGiant.include(
            .gavel,
            .building.shield,
            .university,
            .coins.stacked,
            .banknote.arrow.trianglehead.left.arrow.trianglehead.right,
            .factory,
            .handshake,
            .piggybank,
            .safe,
            .lectern,
            .person._2.hierarchy,
            .certificate,
            .book.and.wifi,
            .book.closed.aged,
            .quill,
            .character.wen.text.justify,
            .book.eyeglasses,
            .bookshelf,
            .pen.fountain,
            .beziercurve.mirror,
            .shuttlecock,
            .paddle.tabletennis,
            .basketball.hoop,
            .podium.star
        )

        // Nhóm 7 & 8 (CTĐT FIT.HTTT)
        SFGiant.include(
            .blueprint,
            .doc._2.tree,
            .coffeebeans,
            .chevron.left.forwardslash.chevron.right.head.profile,
            .camera.movie,
            .waveform.and.text,
            .tower.transmission,
            .cube.connected,
            .pickaxe,
            .chart.network,
            .tablecells.split,
            .key.security,
            .hand.point.up.and.arrow.left.and.right,
            .photo.square.stack,
            .squareshape.controlhandles,
            .cpu.brain,
            .brain.half.circuit.connected,
            .chart.dots.and.line.axis,
            .chart.gantt.axis,
            .spaceship.and.lines.vertical,
            .seedling,
            .exclamationmark.lightbulb,
            .telescope,
            .book.closed.tabs,
            .shirt.tie,
            .chair.office,
            .torch,
            .star.banner,
            .mat.rolled,
            .jumprope,
            .figure.flying,
            .tapemeasure
        )
    }

    public static func isSFGiantSymbol(_ name: String) -> Bool {
        sfGiantSymbolNames.contains(name)
    }

    @MainActor
    public static func resolveSFName(_ name: String) -> SFName? {
        register()
        guard isSFGiantSymbol(name) else { return nil }
        return SFName(named: name)
    }

    @MainActor
    public static func canResolve(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if isSFGiantSymbol(trimmed) {
            return resolveSFName(trimmed)?.nativeImage() != nil
        }
        return systemSymbolExists(trimmed)
    }

    @MainActor
    public static func inlineImage(named name: String, fallback: String = "book.closed") -> Image {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Image(systemName: fallback)
        }
        if isSFGiantSymbol(trimmed) {
            if let image = resolveSFName(trimmed)?.nativeImage() {
                return image
            }
            return Image(systemName: fallback)
        }
        return Image(systemName: systemSymbolExists(trimmed) ? trimmed : fallback)
    }

    @MainActor
    private static func systemSymbolExists(_ name: String) -> Bool {
        #if canImport(AppKit)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #elseif canImport(UIKit)
        return UIImage(systemName: name) != nil
        #else
        return true
        #endif
    }
}

public struct AppSymbolImage: View {
    public let name: String
    public let fallback: String

    public init(_ name: String, fallback: String = "book.closed") {
        self.name = name
        self.fallback = fallback
    }

    public var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let sfName = AppSymbols.resolveSFName(trimmed) {
            SFGiant(sfName)
        } else {
            Image(systemName: trimmed.isEmpty || AppSymbols.isSFGiantSymbol(trimmed) ? fallback : trimmed)
        }
    }
}

public struct AppSymbolLabel: View {
    public let title: String
    public let symbol: String
    public let fallback: String

    public init(_ title: String, symbol: String, fallback: String = "book.closed") {
        self.title = title
        self.symbol = symbol
        self.fallback = fallback
    }

    public var body: some View {
        Label {
            Text(title)
        } icon: {
            AppSymbols.inlineImage(named: symbol, fallback: fallback)
        }
    }
}
