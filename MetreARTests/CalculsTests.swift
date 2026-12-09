import XCTest
import simd

/// Vérifie les formules avec des valeurs connues (exécuté dans le simulateur à chaque compilation).
final class CalculsTests: XCTestCase {
    private let rect6x4: [SIMD3<Float>] = [[0, 0, 0], [6, 0, 0], [6, 0, 4], [0, 0, 4]]

    func testRectangle6x4() {
        XCTAssertEqual(Calc.area(rect6x4), 24, accuracy: 1e-4)
        XCTAssertEqual(Calc.perimeter(rect6x4), 20, accuracy: 1e-4)
        XCTAssertEqual(Calc.area(rect6x4) * 0.15, 3.6, accuracy: 1e-4)
    }

    func testSensDuTourSansEffet() {
        XCTAssertEqual(Calc.area(rect6x4.reversed()), 24, accuracy: 1e-4)
    }

    func testAireEnPlanSurPente() {
        let pente: [SIMD3<Float>] = [[0, 0, 0], [6, 0.5, 0], [6, 0.5, 4], [0, 0, 4]]
        XCTAssertEqual(Calc.area(pente), 24, accuracy: 1e-4)
    }

    func testTriangle345() {
        let t: [SIMD3<Float>] = [[0, 0, 0], [3, 0, 0], [0, 0, 4]]
        XCTAssertEqual(Calc.area(t), 6, accuracy: 1e-4)
        XCTAssertEqual(Calc.perimeter(t), 12, accuracy: 1e-4)
    }

    func testFormeEnL() {
        let l: [SIMD3<Float>] = [[0, 0, 0], [4, 0, 0], [4, 0, 2], [2, 0, 2], [2, 0, 5], [0, 0, 5]]
        XCTAssertEqual(Calc.area(l), 14, accuracy: 1e-4) // 4×2 + 2×3
    }

    func testMoinsDeTroisPoints() {
        XCTAssertEqual(Calc.area([[0, 0, 0], [5, 0, 0]]), 0)
        XCTAssertEqual(Calc.perimeter([[0, 0, 0], [5, 0, 0]]), 5, accuracy: 1e-4)
    }

    func testContreplaque4x8pi() {
        let w = Float(4 * U.ft), h = Float(8 * U.ft)
        let p: [SIMD3<Float>] = [[0, 0, 0], [w, 0, 0], [w, 0, h], [0, 0, h]]
        XCTAssertEqual(Calc.area(p) / U.ft2, 32, accuracy: 1e-3)
        XCTAssertEqual(Calc.perimeter(p), 7.3152, accuracy: 1e-3)
    }

    func testProfondeurMoyenne() {
        let top: [SIMD3<Float>] = [[0, 1.0, 0], [2, 1.2, 0], [2, 1.1, 2]] // niveau moyen 1,1 m
        let fonds: [SIMD3<Float>] = [[1, 0.1, 1], [1, 0.3, 1]]
        let d = Calc.depths(contour: top, bottoms: fonds)
        XCTAssertEqual(d[0], 1.0, accuracy: 1e-4)
        XCTAssertEqual(d[1], 0.8, accuracy: 1e-4)
        XCTAssertTrue(Calc.depths(contour: [], bottoms: fonds).isEmpty)
    }

    func testConversions() {
        XCTAssertEqual(1 / U.yd3, 1.30795, accuracy: 1e-4)
        XCTAssertEqual(U.ft3 * 27, U.yd3, accuracy: 1e-9)
        XCTAssertEqual(U.ft * U.ft, U.ft2, accuracy: 1e-12)
    }

    func testAffichage() {
        XCTAssertEqual(Fmt.len(12.5 * U.ft, imperial: true), "12′ 6″")
        XCTAssertEqual(Fmt.len(0.5, imperial: false), "50 cm")
        XCTAssertEqual(Fmt.len(4, imperial: false), "4 m")
        XCTAssertEqual(Fmt.num(3.6), "3,6")
    }
}
