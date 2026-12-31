import Testing
import GradeCalculatorCore
import GradeCalculatorSymbols

@Suite("SF Giant Symbols Tests")
struct AppSymbolsTests {
    @Test("Trọn bộ 116 biểu tượng SF Giant được đóng gói và nạp thực tế thành công")
    @MainActor
    func all116SFGiantSymbolsResolve() {
        AppSymbols.register()

        let catalogSFGiant = Set(CourseSymbolCatalog.options.filter(\.isSFGiant).map(\.symbolName))
        #expect(catalogSFGiant.count == 92)
        #expect(catalogSFGiant.isSubset(of: AppSymbols.sfGiantSymbolNames))
        #expect(AppSymbols.sfGiantSymbolNames.count == 116)

        let unresolved = AppSymbols.sfGiantSymbolNames.filter { !AppSymbols.canResolve($0) }.sorted()
        #expect(unresolved.isEmpty, "SF Giant symbols failed to resolve: \(unresolved)")
    }
}
