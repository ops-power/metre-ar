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
        // Terrain en pente : y = 1 + 0,1·x − 0,05·z ; au point (1, 1), le terrain est à 1,05 m
        let top: [SIMD3<Float>] = [[0, 1.0, 0], [2, 1.2, 0], [2, 1.1, 2]]
        let fonds: [SIMD3<Float>] = [[1, 0.1, 1], [1, 0.3, 1]]
        let d = Calc.depths(contour: top, bottoms: fonds)
        XCTAssertEqual(d[0], 0.95, accuracy: 1e-4)
        XCTAssertEqual(d[1], 0.75, accuracy: 1e-4)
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

    // MARK: Scan d'un tas

    private let carre: [SIMD3<Float>] = [[-1.5, 0, -1.5], [1.5, 0, -1.5], [1.5, 0, 1.5], [-1.5, 0, 1.5]]

    /// Sol plat : deux grands triangles à la hauteur y, couvrant tout le carré de base.
    private func sol(_ y: Float = 0) -> [SIMD3<Float>] {
        [[-2, y, -2], [2, y, -2], [2, y, 2], [-2, y, -2], [2, y, 2], [-2, y, 2]]
    }

    /// Cône de rayon r et hauteur h posé sur le sol, en triangles (éventail depuis le sommet).
    private func cone(r: Float, h: Float, n: Int = 128) -> [SIMD3<Float>] {
        var t: [SIMD3<Float>] = []
        for i in 0..<n {
            let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
            t += [[0, h, 0], [r * cos(a0), 0, r * sin(a0)], [r * cos(a1), 0, r * sin(a1)]]
        }
        return t
    }

    func testTasConique() {
        // Volume exact d'un cône : π·r²·h/3 = π/3 ≈ 1,0472 m³ pour r = 1 m, h = 1 m
        let r = Calc.stockpile(triangles: sol() + cone(r: 1, h: 1), base: carre, cell: 0.02)!
        XCTAssertEqual(r.volume, Double.pi / 3, accuracy: Double.pi / 3 * 0.02)
        XCTAssertEqual(r.maxHeight, 1, accuracy: 0.03)
        XCTAssertEqual(r.baseArea, 9, accuracy: 0.05)
        XCTAssertEqual(r.coverage, 1, accuracy: 0.001)
    }

    func testTasSurTerrainEnPente() {
        // Même cône, mais tout incliné : sol y = 0,1·x. Le volume ne doit pas changer.
        func incline(_ p: [SIMD3<Float>]) -> [SIMD3<Float>] { p.map { [$0.x, $0.y + 0.1 * $0.x, $0.z] } }
        let r = Calc.stockpile(triangles: incline(sol() + cone(r: 1, h: 1)), base: incline(carre), cell: 0.02)!
        XCTAssertEqual(r.volume, Double.pi / 3, accuracy: Double.pi / 3 * 0.03)
    }

    func testBoiteAvecTrouDeScan() {
        // Dessus plat à 0,5 m sur 1 × 1 m, sans le sol autour : seules les cases sous la boîte sont scannées,
        // le reste est comblé par les voisins. On vérifie surtout que le calcul ne plante pas et signale la couverture.
        let top: [SIMD3<Float>] = [[-0.5, 0.5, -0.5], [0.5, 0.5, -0.5], [0.5, 0.5, 0.5], [-0.5, 0.5, -0.5], [0.5, 0.5, 0.5], [-0.5, 0.5, 0.5]]
        let r = Calc.stockpile(triangles: sol() + top, base: carre, cell: 0.05)!
        XCTAssertEqual(r.volume, 0.5, accuracy: 0.03)
        let seul = Calc.stockpile(triangles: top, base: carre, cell: 0.05)!
        XCTAssertLessThan(seul.coverage, 0.2)
    }

    func testPlanDuSol() {
        let p: [SIMD3<Float>] = [[0, 1, 0], [2, 1.2, 0], [0, 1.4, 2], [2, 1.6, 2]] // y = 1 + 0,1x + 0,2z
        let g = Calc.groundPlane(p)
        XCTAssertEqual(g.a, 0.1, accuracy: 1e-4)
        XCTAssertEqual(g.b, 0.2, accuracy: 1e-4)
        XCTAssertEqual(g.c, 1.0, accuracy: 1e-4)
    }

    func testMasseVolumiqueSelonHumidite() {
        let terre = materials[4]
        XCTAssertEqual(terre.density(0), 1.3)
        XCTAssertEqual(terre.density(3), 1.9)
        XCTAssertEqual(terre.density(9), 1.9) // valeur hors plage bornée
        XCTAssertEqual(humidityLevels.count, terre.densities.count)
    }

    func testFoisonnementAutomatique() {
        let terre = materials[4], beton = materials[1]
        XCTAssertEqual(SwellMode.auto.percent(material: terre, manual: 5), 25)
        XCTAssertEqual(SwellMode.auto.percent(material: beton, manual: 5), 0)
        XCTAssertEqual(SwellMode.manual.percent(material: terre, manual: 5), 5)
        XCTAssertEqual(SwellMode.none.percent(material: terre, manual: 5), 0)
        // 10 m³ de terre en place → 12,5 m³ en vrac
        XCTAssertEqual(10 * (1 + SwellMode.auto.percent(material: terre, manual: 0) / 100), 12.5, accuracy: 1e-9)
    }

    // MARK: Plan à l'échelle

    func testEchellePlan() {
        // 1:50 → 1 m réel = 20 mm = 56,69 points
        XCTAssertEqual(PlanScale.pointsPerMeter(50), 56.693, accuracy: 0.001)
        // Rectangle 6 × 4 m dans une zone de 540 × 520 pt : 1:25 trop grand (680 pt), 1:50 tient (340 pt)
        XCTAssertEqual(PlanScale.best(width: 6, height: 4, boxW: 540, boxH: 520), 50)
        // Terrain 30 × 20 m : 1:200 (425 × 283 pt)
        XCTAssertEqual(PlanScale.best(width: 30, height: 20, boxW: 540, boxH: 520), 200)
        XCTAssertEqual(PlanScale.barLength(drawingWidth: 6), 1)
        XCTAssertEqual(PlanScale.barLength(drawingWidth: 30), 5)
        XCTAssertEqual(PlanScale.gridStep(50), 0.25)  // 0,25 m = 14,2 pt
        XCTAssertEqual(PlanScale.gridStep(200), 1)    // 1 m = 14,2 pt
    }

    // MARK: Équerrage

    func testOrientationDuContour() {
        let r: [SIMD2<Double>] = [[0, 0], [4, 0], [4, 3], [0, 3]]
        let tourne = Geo2.rotate(r, by: 20 * .pi / 180)
        XCTAssertEqual(Geo2.dominantAngle(tourne) * 180 / .pi, 20, accuracy: 0.01)
        XCTAssertEqual(Geo2.dominantAngle(r), 0, accuracy: 1e-9)
    }

    func testEquerrageRectangleImparfait() {
        // Rectangle 4 × 3 m mesuré avec quelques centimètres d'erreur, et tourné de 12°
        let mesure: [SIMD2<Double>] = Geo2.rotate([[0, 0], [4.02, 0.06], [3.98, 3.04], [-0.03, 2.97]], by: 12 * .pi / 180)
        let r = Geo2.square(mesure)
        for a in Geo2.cornerAngles(r.points) { XCTAssertEqual(a, 90, accuracy: 0.01) }
        XCTAssertEqual(Geo2.area(r.points), 12, accuracy: 0.15)
        XCTAssertEqual(r.fixed, 4) // écarts de 0,09° à 0,42°
    }

    func testEquerrageGardeLesCoinsEnBiais() {
        // Forme avec un coin coupé à 45° : ce côté doit rester en biais
        let p: [SIMD2<Double>] = [[0, 0], [5, 0.05], [5.02, 3], [2, 3], [0, 1]]
        let r = Geo2.square(p)
        let angles = Geo2.cornerAngles(r.points)
        XCTAssertEqual(angles.filter { abs($0 - 90) < 0.01 }.count, 3)
        XCTAssertEqual(angles.filter { abs($0 - 135) < 3 }.count, 2)
    }

    func testEquerrageFormeEnL() {
        let l: [SIMD2<Double>] = [[0, 0], [4, 0.04], [4.03, 2], [2, 1.97], [2.04, 5], [0.02, 5.03]]
        let r = Geo2.square(l)
        for a in Geo2.cornerAngles(r.points) { XCTAssertTrue(abs(a - 90) < 0.01 || abs(a - 270) < 0.01 || abs(a - 90) < 0.01) }
        XCTAssertEqual(Geo2.area(r.points), 14, accuracy: 0.25)
    }

    func testNettoyagePointsDoublesEtAlignes() {
        let p: [SIMD2<Double>] = [[0, 0], [0.01, 0], [2, 0], [4, 0.02], [4, 3], [0, 3]]
        let c = Geo2.clean(p)
        XCTAssertEqual(c.count, 4)
    }

    // MARK: Ossature et unités

    func testOssatureMur32PiedsA16Pouces() {
        // Mur de 32 pi, montants à 16 po c/c : 384/16 = 24 espaces → 25 montants ; marge +1 par 10 pi → +4
        let r = Framing.compute(walls: [32 * U.ft], wallHeight: 8 * U.ft, corners: 0, openings: [])
        XCTAssertEqual(r.baseStuds, 25)
        XCTAssertEqual(r.wasteStuds, 4)
        XCTAssertEqual(r.studs, 29)
        XCTAssertEqual(r.studLabel, "92 ⅝″ (précoupé mur 8 pi)")
        XCTAssertEqual(r.plateLinearFt, 96, accuracy: 1e-6)   // 1 lisse + 2 sablières
        XCTAssertEqual(r.platePieces, 6)                       // 96 / 16
    }

    func testOssatureAvecCoinsEtPorte() {
        // Pièce 12 × 10 pi, une porte de 36 po : 4 coins, 2 montants retirés, 4 ajoutés
        let w = [12, 10, 12, 10].map { $0 * U.ft }
        let r = Framing.compute(walls: w, wallHeight: 8 * U.ft, corners: 4,
                                openings: [FramingOpening(width: 36 * U.inch, height: 80 * U.inch, isDoor: true)], waste: .none)
        XCTAssertEqual(r.baseStuds, 10 + 9 + 10 + 9)
        XCTAssertEqual(r.cornerStuds, 8)
        XCTAssertEqual(r.removedStuds, 2)
        XCTAssertEqual(r.openingStuds, 4)
        XCTAssertEqual(r.studs, 38 + 8 + 4 - 2)
        XCTAssertEqual(r.headers, [39])
        XCTAssertEqual(r.cripples, 3)
    }

    func testPiedsPoucesFractions() {
        XCTAssertEqual(Fmt.ftIn((32 * 12 + 4.5) * U.inch), "32′ 4 ½″")
        XCTAssertEqual(Fmt.ftIn(92.625 * U.inch), "7′ 8 ⅝″")
        XCTAssertEqual(Fmt.ftIn(0.25 * U.inch), "¼″")
        let mm = Fmt.L(1.5, .mm)
        XCTAssertTrue(mm.hasSuffix(" mm") && mm.hasPrefix("1") && mm.contains("500"))
    }

    // MARK: Pouces et échelles impériales

    func testPoucesEtOuvertures() {
        XCTAssertEqual(Fmt.inches(36 * U.inch), "36″")
        XCTAssertEqual(Fmt.inches(35.5 * U.inch), "35 ½″")
        XCTAssertEqual(Fmt.opening(36 * U.inch, 80 * U.inch, .imperial), "36″ × 80″")
        XCTAssertEqual(Fmt.S(10 * U.inch, .imperial), "10″")
        XCTAssertEqual(Fmt.S(12 * U.ft, .imperial), "12′ 0″")
    }

    func testEchellesImperiales() {
        // Maison de 32 × 24 pi dans une zone de 460 × 420 pt : ¼″ (1:48) trop grand (576 pt), ³⁄₁₆″ (1:64) tient (432 pt)
        XCTAssertEqual(PlanScale.best(width: 32 * U.ft, height: 24 * U.ft, boxW: 460, boxH: 420, imperial: true), 64)
        // 50 × 40 pi : seulement à ⅛″ (1:96)
        XCTAssertEqual(PlanScale.best(width: 50 * U.ft, height: 40 * U.ft, boxW: 460, boxH: 420, imperial: true), 96)
        XCTAssertEqual(PlanScale.label(96, imperial: true), "⅛″ = 1′-0″  (1:96)")
        XCTAssertEqual(PlanScale.barLength(drawingWidth: 32 * U.ft, imperial: true), 8 * U.ft, accuracy: 1e-9)
        // À ⅛″ = 1′ : 1 pi = 9 pt → grille de 2 pi (18 pt)
        XCTAssertEqual(PlanScale.gridStep(96, imperial: true), 2 * U.ft, accuracy: 1e-9)
    }

    // MARK: Familles de matériaux

    func testFamillesDeMateriaux() {
        XCTAssertEqual(Material.named("0-¾″ (MG-20)")?.group, "Agrégats")
        XCTAssertEqual(Material.named("Pierre nette ¾″")?.precision, "Bonne")
        XCTAssertEqual(Material.named("Terre noire / végétale, humidité élevée")?.group, "Terres")
        XCTAssertEqual(Material.named("Paillis")?.group, "Autre")
        XCTAssertEqual(materials.map(\.id), Array(0..<materials.count))   // l'id sert d'index
    }

    // MARK: Composition des murs

    func testCompositionMurExterieur32Pieds() {
        // Mur extérieur porteur de 32 × 8 pi, une porte de 36 × 80 po
        let r = Assembly.compute(AssemblyInput(walls: [WallSpec(length: 32 * U.ft, type: .exterior)],
                                               openings: [FramingOpening(width: 36 * U.inch, height: 80 * U.inch, isDoor: true)]))
        XCTAssertEqual(r.anchorBolts, 5)                 // 32/8 + 1
        XCTAssertEqual(r.sillPieces, 2)                  // 32 pi de lisse d'assise
        XCTAssertEqual(r.framing.plateLinearFt, 96, accuracy: 1e-6)
        XCTAssertEqual(r.extNetFt2, 256 - 20, accuracy: 1e-6)   // 32 × 8 − 3 × 6,67
        XCTAssertEqual(r.sheathingSheets, 9)             // 236 × 1,1 / 32 = 8,1 → 9
        XCTAssertEqual(r.gypsumSheets, 9)                // une face
        XCTAssertEqual(r.vaporRolls, 1)
        XCTAssertEqual(r.headers.first?.size, "2-2x6")
        XCTAssertEqual(r.headers.first?.stockFt, 8)       // 39 po → 8 pi
    }

    func testLinteauxSelonPorteeEtCharge() {
        XCTAssertEqual(Assembly.headerSize(spanIn: 36, wall: .exterior, load: .roof), "2-2x6")
        XCTAssertEqual(Assembly.headerSize(spanIn: 72, wall: .exterior, load: .roof), "2-2x10")
        XCTAssertEqual(Assembly.headerSize(spanIn: 72, wall: .exterior, load: .roofOne), "2-2x12")
        XCTAssertEqual(Assembly.headerSize(spanIn: 120, wall: .exterior, load: .roof), "LVL ou poutre (ingénieur)")
        XCTAssertEqual(Assembly.headerSize(spanIn: 36, wall: .partition, load: .roofTwo), "2x4 à plat (non porteur)")
    }

    func testCloisonDeuxFacesDeGypse() {
        let r = Assembly.compute(AssemblyInput(walls: [WallSpec(length: 10 * U.ft, type: .partition)], tJunctions: 2))
        XCTAssertEqual(r.framing.tStuds, 4)
        XCTAssertEqual(r.sheathingSheets, 0)             // pas de revêtement extérieur sur une cloison
        XCTAssertEqual(r.gypsumSheets, 6)                // 2 × 80 pi² × 1,1 / 32 = 5,5 → 6
        XCTAssertEqual(r.anchorBolts, 0)
    }

    // MARK: Tableau officiel des linteaux composés

    func testTableauLinteauxValeursOfficielles() {
        // Quelques cases relevées dans le tableau (S-P-F, Hem-Fir, D.Fir-L)
        XCTAssertEqual(HeaderTable.rows[.spf]?[0].spans[2], 2.21)     // 3-38×184 à 2,0 kPa
        XCTAssertEqual(HeaderTable.rows[.spf]?[8].spans[4], 3.40)     // 5-38×286 à 3,0 kPa
        XCTAssertEqual(HeaderTable.rows[.hemFir]?[4].spans[1], 3.38)  // 4-38×235 à 1,5 kPa
        XCTAssertEqual(HeaderTable.rows[.dfl]?[6].spans[0], 3.77)     // 3-38×286 à 1,0 kPa
        for (_, rows) in HeaderTable.rows {
            XCTAssertEqual(rows.count, 9)
            for r in rows { XCTAssertEqual(r.spans, r.spans.sorted(by: >)) }   // portée décroît avec la neige
        }
    }

    func testChoixDuLinteauSelonLeTableau() {
        // Ouverture de 6 pi (1,83 m), S-P-F, neige 2,5 kPa, fermes de 32 pi (longueur supportée 4,88 m)
        let p = HeaderTable.pick(spanM: 72 * U.inch, species: .spf, snowKPa: 2.5, supportedM: 16 * U.ft)
        XCTAssertEqual(p?.plies, 3); XCTAssertEqual(p?.depth, 184)    // 2,01 m ≥ 1,83 m
        // 8 pi (2,44 m) à 3,0 kPa, en 3 plis seulement (mur de 2x6) : 3-38×184 (1,86) et 3-38×235 (2,27) trop courts,
        // 3-38×286 (2,63) suffit.
        let q = HeaderTable.pick(spanM: 96 * U.inch, species: .spf, snowKPa: 3.0, supportedM: 4.9, plies: [3])
        XCTAssertEqual(q?.depth, 286)                                // en 3 plis seulement (mur de 2x6) : 3 × 2x12
        XCTAssertNil(HeaderTable.pick(spanM: 2, species: .spf, snowKPa: 3.5, supportedM: 4.9))   // neige hors tableau
        XCTAssertNil(HeaderTable.pick(spanM: 2, species: .spf, snowKPa: 2.0, supportedM: 5.5))   // longueur supportée hors tableau
        XCTAssertEqual(HeaderTable.supportedFactor(3.6), 1.10)
        XCTAssertEqual(HeaderTable.supportedFactor(2.4), 1.25)
    }

    // MARK: Qualité de la prise de données

    func testJaugeDeQualite() {
        let ideal = Quality.evaluate(QualityInput(distance: 0.8, jitterMM: 1, speed: 0.05, lux: 1000, confidence: 2, lidar: true))
        XCTAssertGreaterThanOrEqual(ideal.score, 95)
        XCTAssertEqual(ideal.level, "Optimale")
        let loin = Quality.evaluate(QualityInput(distance: 3.5, lidar: true))
        XCTAssertLessThan(loin.score, 80)
        XCTAssertTrue(loin.hint.hasPrefix("Approchez-vous"))
        let tremble = Quality.evaluate(QualityInput(distance: 1, jitterMM: 10, lidar: true))
        XCTAssertEqual(tremble.hint, "Tenez l'iPhone immobile")
        XCTAssertEqual(Quality.evaluate(QualityInput(hasTarget: false)).score, 0)
        XCTAssertGreaterThan(loin.sigma, ideal.sigma)
    }

    func testMedianeEtTremblement() {
        let p: [SIMD3<Float>] = [[1, 0, 0], [1.002, 0, 0], [0.998, 0, 0], [1.5, 0, 0], [1.001, 0, 0]]  // une lecture aberrante
        XCTAssertEqual(Double(Calc.median(p)!.x), 1.001, accuracy: 1e-6)
        XCTAssertGreaterThan(Calc.jitter(p), 0.1)
        XCTAssertEqual(Calc.jitter([[0, 0, 0], [0, 0, 0]]), 0)
    }

    func testIncertitudeDeLAire() {
        // Rectangle 4 × 3 m, coins à ± 1 cm : σA ≈ √2 × 0,01 × 5 = 0,071 m²
        let r: [SIMD2<Double>] = [[0, 0], [4, 0], [4, 3], [0, 3]]
        XCTAssertEqual(Quality.areaSigma(r, sigma: 0.01), 0.0707, accuracy: 1e-3)
    }

    // MARK: Longueurs à acheter

    func testMontantsEnLongueursPleines() {
        func label(_hFt: Double) -> String {
            Framing.compute(walls: [16 * U.ft], wallHeight: _hFt * U.ft, corners: 0, openings: [], fullLength: true).studLabel
        }
        XCTAssertEqual(label(_hFt: 8), "8 pi")      // mur de 8 pi → 2x4 × 8 pi
        XCTAssertEqual(label(_hFt: 9), "10 pi")     // mur de 9 pi → 2x4 × 10 pi
        XCTAssertEqual(label(_hFt: 10), "12 pi")    // mur de 10 pi → 2x4 × 12 pi
        XCTAssertEqual(label(_hFt: 11), "12 pi")
        XCTAssertEqual(label(_hFt: 12), "14 pi")
        XCTAssertEqual(label(_hFt: 7.5), "8 pi")
    }

    func testLissesMurParMur() {
        XCTAssertEqual(Framing.plateCuts(lengthFt: 16), [16])
        XCTAssertEqual(Framing.plateCuts(lengthFt: 10), [10])
        XCTAssertEqual(Framing.plateCuts(lengthFt: 22), [16, 8])
        XCTAssertEqual(Framing.plateCuts(lengthFt: 9), [10])
        // Deux murs porteurs de 16 pi et 10 pi : 3 × 16 pi et 3 × 10 pi
        let r = Assembly.compute(AssemblyInput(walls: [WallSpec(length: 16 * U.ft, type: .exterior), WallSpec(length: 10 * U.ft, type: .exterior)],
                                               waste: .none))
        XCTAssertEqual(r.plateStock, [16: 3, 10: 3])
    }
}
