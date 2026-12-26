import Core
import Foundation
import Testing

@Suite("NaturalStringComparator")
struct NaturalStringComparatorTests {
    @Test("Ordena páginas numéricamente en lugar de alfabéticamente")
    func sortsPagesNaturally() {
        let input = ["page_10.png", "page_2.png", "page_1.png", "page_20.png", "page_3.png"]
        let sorted = NaturalStringComparator.sorted(input)
        #expect(sorted == ["page_1.png", "page_2.png", "page_3.png", "page_10.png", "page_20.png"])
    }
}

@Suite("VolumeOrderParser")
struct VolumeOrderParserTests {
    @Test("Reconoce prefijos comunes, decimales y orden numérico")
    func parsesStandardAndDecimalVolumes() {
        let v1 = VolumeOrderParser.parse(fileName: "Berserk - Tomo 1.cbz")
        let v2 = VolumeOrderParser.parse(fileName: "Berserk - Tomo 02.cbr")
        let v10 = VolumeOrderParser.parse(fileName: "Berserk - Tomo 10.pdf")
        let v125 = VolumeOrderParser.parse(fileName: "Manga 12.5.cbz")
        let vol = VolumeOrderParser.parse(fileName: "Vol. 04 - Capitulo.cbz")
        let leading = VolumeOrderParser.parse(fileName: "06 - Nombre del tomo.cbz")

        #expect(v1.displayOrder == 1)
        #expect(v2.displayOrder == 2)
        #expect(v10.displayOrder == 10)
        #expect(v2.displayOrder < v10.displayOrder)
        #expect(v125.displayOrder == 12.5)
        #expect(vol.displayOrder == 4)
        #expect(leading.displayOrder == 6)
        #expect(!v1.needsOrderReview)
        #expect(!leading.needsOrderReview)
    }

    @Test("Detecta especiales y marca nombres ambiguos para revisión")
    func detectsSpecialsAndAmbiguous() {
        let extra = VolumeOrderParser.parse(fileName: "Extra Especial.cbz")
        let ambiguous = VolumeOrderParser.parse(fileName: "Recopilacion sin numero.cbz")

        #expect(extra.isSpecial)
        #expect(ambiguous.needsOrderReview)
        #expect(ambiguous.confidence < 0.5)
    }
}

@Suite("SpreadCalculator")
struct SpreadCalculatorTests {
    @Test("RTL pone la primera página sola a la derecha y empareja desde la página 2")
    func buildsRTLSpreads() {
        let pages = (0..<5).map { PageDescriptor(index: $0, width: 1000, height: 1500) }
        let spreads = SpreadCalculator.buildSpreads(pages: pages, direction: .rtl, doublePageEnabled: true)

        #expect(spreads.count == 3)
        #expect(spreads[0].leftPageIndex == nil && spreads[0].rightPageIndex == 0)
        #expect(spreads[1].leftPageIndex == 2 && spreads[1].rightPageIndex == 1)
        #expect(spreads[2].leftPageIndex == 4 && spreads[2].rightPageIndex == 3)
    }

    @Test("LTR pone la primera página sola a la izquierda y panorámica siempre va sola")
    func buildsLTRWithPanoramic() {
        let pages = [
            PageDescriptor(index: 0, width: 1000, height: 1500),
            PageDescriptor(index: 1, width: 1000, height: 1500),
            PageDescriptor(index: 2, width: 2200, height: 1500), // panorámica
            PageDescriptor(index: 3, width: 1000, height: 1500),
            PageDescriptor(index: 4, width: 1000, height: 1500)
        ]
        let spreads = SpreadCalculator.buildSpreads(pages: pages, direction: .ltr, doublePageEnabled: true)

        #expect(spreads[0].leftPageIndex == 0 && spreads[0].rightPageIndex == nil)
        #expect(spreads[1].leftPageIndex == 1 && spreads[1].rightPageIndex == nil)
        #expect(spreads[2].isPanoramicSingle && spreads[2].pageIndices == [2])
        #expect(spreads[3].leftPageIndex == 3 && spreads[3].rightPageIndex == 4)
    }
}

@Suite("ReadingSessionTracker")
struct ReadingSessionTrackerTests {
    @Test("Abrir o ver pág. 1 no inicia lectura; ver pág. 2 sí dispara ValidReadStarted; última página dispara Completed")
    func enforcesValidReadAndCompletion() {
        let volId = UUID()
        let t0 = Date(timeIntervalSince1970: 1_000)

        let opened = ReadingSessionTracker.onVolumeOpened(volumeId: volId, existingProgress: nil, totalPages: 10, at: t0)
        #expect(!opened.progress.isStarted)
        #expect(opened.emittedEvents.map(\.eventType) == [.opened])

        let p0 = ReadingSessionTracker.onPageViewed(volumeId: volId, pageIndex: 0, totalPages: 10, currentProgress: opened.progress, at: t0.addingTimeInterval(5))
        #expect(!p0.progress.isStarted)
        #expect(!p0.emittedEvents.contains { $0.eventType == .validReadStarted })

        let p1 = ReadingSessionTracker.onPageViewed(volumeId: volId, pageIndex: 1, totalPages: 10, currentProgress: p0.progress, at: t0.addingTimeInterval(10))
        #expect(p1.progress.isStarted)
        #expect(p1.progress.firstValidReadAtUtc != nil)
        #expect(p1.emittedEvents.contains { $0.eventType == .validReadStarted })

        let last = ReadingSessionTracker.onPageViewed(volumeId: volId, pageIndex: 9, totalPages: 10, currentProgress: p1.progress, at: t0.addingTimeInterval(60))
        #expect(last.progress.completionPercent == 100)
        #expect(last.emittedEvents.contains { $0.eventType == .completed })
    }
}
