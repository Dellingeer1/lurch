import Foundation
import SearchCore
import SQLite3

/// Ejecuta todas las pruebas de `SearchCore`.
@MainActor
func runSearchChecks() {
    // MARK: - TextNormalizer

    check(
        TextNormalizer.normalize("Configuración") == "configuracion",
        "normalize(\"Configuración\") debe devolver \"configuracion\""
    )
    check(
        TextNormalizer.tokens("  Hola   Mundo ") == ["hola", "mundo"],
        "tokens(\"  Hola   Mundo \") debe devolver [\"hola\", \"mundo\"]"
    )
    check(
        TextNormalizer.tokens("") == [],
        "tokens(\"\") debe devolver []"
    )
    check(
        TextNormalizer.tokens("   \t\n  ") == [],
        "tokens con solo espacios debe devolver []"
    )
    check(
        TextNormalizer.normalize("ÑANDÚ") == "nandu",
        "normalize(\"ÑANDÚ\") debe devolver \"nandu\""
    )
    check(
        TextNormalizer.tokens("  Configuración   del   Sistema ") == ["configuracion", "del", "sistema"],
        "tokens debe normalizar diacríticos, minúsculas y espacios múltiples"
    )

    // MARK: - Ranker (sección 6)

    let fixedNow = Date(timeIntervalSince1970: 1_760_000_000)

    // 1. "saf" → Safari antes que safety.pdf
    do {
        let safari = SearchCandidate(
            name: "Safari",
            fsName: "Safari.app",
            path: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app",
            isApp: true
        )
        let safetyPDF = SearchCandidate(
            name: "safety.pdf",
            fsName: "safety.pdf",
            path: "/Users/test/Documents/safety.pdf",
            isApp: false,
            lastUsed: fixedNow.addingTimeInterval(-3_600)
        )
        let ranked = Ranker.rank(candidates: [safetyPDF, safari], query: "saf", now: fixedNow)
        check(ranked.count == 2, "\"saf\" debe devolver ambos candidatos")
        check(ranked.first?.candidate.name == "Safari", "\"saf\" debe ordenar Safari antes que safety.pdf")
    }

    // 2. "vsc" → Visual Studio Code (acrónimo)
    do {
        let vscode = SearchCandidate(
            name: "Visual Studio Code",
            fsName: "Visual Studio Code.app",
            path: "/Applications/Visual Studio Code.app",
            isApp: true
        )
        let ranked = Ranker.rank(candidates: [vscode], query: "vsc", now: fixedNow)
        check(ranked.count == 1 && ranked[0].candidate.name == "Visual Studio Code", "\"vsc\" debe encontrar Visual Studio Code por acrónimo")
        check(ranked.first?.score == 90, "\"vsc\" sobre Visual Studio Code debe sumar 90 puntos (50 + 40)")
    }

    // 3. "conf sist" y "configuracion" → Configuración del Sistema
    do {
        let settings = SearchCandidate(
            name: "Configuración del Sistema",
            fsName: "System Settings.app",
            path: "/System/Applications/System Settings.app",
            isApp: true
        )
        let byTwoTokens = Ranker.rank(candidates: [settings], query: "conf sist", now: fixedNow)
        check(byTwoTokens.first?.candidate.name == "Configuración del Sistema", "\"conf sist\" debe encontrar Configuración del Sistema")
        check(byTwoTokens.first?.score == 110, "\"conf sist\" debe puntuar 110 (promedio 70 + 40 app)")

        let byOneToken = Ranker.rank(candidates: [settings], query: "configuracion", now: fixedNow)
        check(byOneToken.first?.candidate.name == "Configuración del Sistema", "\"configuracion\" debe encontrar Configuración del Sistema")
        check(byOneToken.first?.score == 120, "\"configuracion\" debe puntuar 120 (80 + 40 app)")
    }

    // 4. "mensual" → informemensual.pdf por subcadena
    do {
        let report = SearchCandidate(
            name: "informemensual.pdf",
            fsName: "informemensual.pdf",
            path: "/Users/test/Documents/informemensual.pdf",
            isApp: false
        )
        let ranked = Ranker.rank(candidates: [report], query: "mensual", now: fixedNow)
        check(ranked.count == 1 && ranked[0].candidate.name == "informemensual.pdf", "\"mensual\" debe encontrar informemensual.pdf por subcadena")
        check(ranked.first?.score == 30, "\"mensual\" en informemensual.pdf debe puntuar 30 (subcadena)")
    }

    // 5. Un archivo en ~/Library/... queda debajo del mismo nombre en ~/Documents
    do {
        let inLibrary = SearchCandidate(
            name: "notas.txt",
            fsName: "notas.txt",
            path: "/Users/test/Library/Application Support/notas.txt",
            isApp: false
        )
        let inDocuments = SearchCandidate(
            name: "notas.txt",
            fsName: "notas.txt",
            path: "/Users/test/Documents/notas.txt",
            isApp: false
        )
        let ranked = Ranker.rank(candidates: [inLibrary, inDocuments], query: "notas", now: fixedNow)
        check(ranked.count == 2, "\"notas\" debe devolver ambos archivos")
        check(ranked.first?.candidate.path == inDocuments.path, "Archivo en ~/Documents debe quedar arriba del mismo nombre en ~/Library")
        check((ranked[0].score - ranked[1].score) >= 40, "La penalización de /Library/ debe ser al menos 40 puntos")
    }

    // 6. Penalización por componente: go/pkg/mod y no falsos positivos por subcadena
    do {
        let inGoPkgMod = SearchCandidate(
            name: "proto.go",
            fsName: "proto.go",
            path: "/Users/test/go/pkg/mod/google.golang.org/protobuf/proto.go",
            isApp: false
        )
        let inDocuments = SearchCandidate(
            name: "proto.go",
            fsName: "proto.go",
            path: "/Users/test/Documents/proto.go",
            isApp: false
        )
        let ranked = Ranker.rank(candidates: [inGoPkgMod, inDocuments], query: "proto", now: fixedNow)
        check(ranked.count == 2, "\"proto\" debe devolver ambos archivos")
        check(ranked.first?.candidate.path == inDocuments.path, "Ruta en go/pkg/mod debe quedar debajo del mismo nombre en ~/Documents")
        check((ranked[0].score - ranked[1].score) >= 40, "La penalización de go/pkg/mod debe ser al menos 40 puntos")

        check(Ranker.isPenalizedPath("/Users/test/go/pkg/mod/x/y.go"), "go/pkg/mod debe ser penalizado")
        check(Ranker.isPenalizedPath("/Users/test/proj/node_modules/pkg/index.js"), "node_modules debe ser penalizado")
        check(Ranker.isPenalizedPath("/Users/test/proj/.obsidian/workspace.json"), "componente que empieza por '.' debe ser penalizado")
        check(Ranker.isPenalizedPath("/Applications/Safari.app/Contents/Info.plist"), ".app/Contents debe ser penalizado")
        check(Ranker.isPenalizedPath("/Users/test/proj/target/release/bin"), "target debe ser penalizado")
        check(!Ranker.isPenalizedPath("/Applications/Safari.app"), "Safari.app en sí no debe ser penalizado")
        check(!Ranker.isPenalizedPath("/Users/test/Documents/rebuild_library.txt"), "Comparación por componente no debe penalizar subcadenas como rebuild_library")

        // Excepciones de la penalización por Library (sección 6)
        check(!Ranker.isPenalizedPath("/System/Library/CoreServices/Finder.app"), "Finder.app directamente en /System/Library/CoreServices/ no debe ser penalizado")
        check(Ranker.isPenalizedPath("/System/Library/CoreServices/Finder.app/Contents/Info.plist"), "Contenido interno de Finder.app sí debe ser penalizado")
        check(!Ranker.isPenalizedPath("/Users/test/Library/CloudStorage/GoogleDrive-a@b.com/doc.pdf"), "Archivo en ~/Library/CloudStorage/ no debe ser penalizado")
        check(!Ranker.isPenalizedPath("/Users/test/Library/Mobile Documents/com~apple~CloudDocs/nota.txt"), "Archivo en ~/Library/Mobile Documents/ no debe ser penalizado")
        check(Ranker.isPenalizedPath("/Users/test/Library/Caches/x"), "~/Library/Caches/x debe seguir penalizado")
    }

    // 7. Uso según macOS (kMDItemUseCount)
    do {
        let frequent = SearchCandidate(
            name: "Proyectos",
            fsName: "Proyectos",
            path: "/Users/test/Proyectos",
            isApp: false,
            useCount: 54
        )
        let unused = SearchCandidate(
            name: "Proyectos",
            fsName: "Proyectos",
            path: "/Users/test/Backup/Proyectos",
            isApp: false,
            useCount: nil
        )
        let scoreFrequent = Ranker.score(candidate: frequent, query: "proy", now: fixedNow) ?? 0
        let scoreUnused = Ranker.score(candidate: unused, query: "proy", now: fixedNow) ?? 0
        check(scoreFrequent == 105, "useCount=54 debe sumar el tope +25 (80 prefijo + 25 = 105)")
        check(scoreFrequent > scoreUnused, "Candidato con useCount debe quedar sobre uno sin useCount")

        let smallUse = SearchCandidate(
            name: "doc.pdf",
            fsName: "doc.pdf",
            path: "/Users/test/Documents/doc.pdf",
            isApp: false,
            useCount: 3 // 6 * log2(4) = 12
        )
        check(Ranker.score(candidate: smallUse, query: "doc", now: fixedNow) == 112, "useCount=3 debe sumar 12 (100 exacta + 12 = 112)")
    }

    // 8. Aprendizaje por consulta (latching, sección 6.1): "pro" → ~/Proyectos hace que "pr" gane a Vista Previa y Centro de Impresión
    do {
        let proyectosPath = "/Users/test/Proyectos"
        let proyectos = SearchCandidate(
            name: "Proyectos",
            fsName: "Proyectos",
            path: proyectosPath,
            isApp: false
        )
        let vistaPrevia = SearchCandidate(
            name: "Vista Previa",
            fsName: "Preview.app",
            path: "/System/Applications/Preview.app",
            isApp: true
        )
        let centroImpresion = SearchCandidate(
            name: "Centro de Impresión",
            fsName: "Print Center.app",
            path: "/System/Applications/Utilities/Print Center.app",
            isApp: true
        )

        let entry = UsageEntry(count: 1, lastUsed: fixedNow)
        let snapshot = UsageSnapshot(
            byQuery: ["pro": [proyectosPath: entry]],
            byPath: [proyectosPath: entry]
        )

        let ranked = Ranker.rank(
            candidates: [vistaPrevia, centroImpresion, proyectos],
            query: "pr",
            usage: snapshot,
            now: fixedNow
        )
        check(ranked.count == 3, "\"pr\" debe devolver los 3 candidatos")
        check(
            ranked.first?.candidate.path == proyectosPath,
            "Con \"pro\" → ~/Proyectos guardado, \"pr\" debe dejar ~/Proyectos encima de Vista Previa y Centro de Impresión"
        )
        // Proyectos: 80 (prefijo) + 40 (latching 1 vez) + 10 (aprendizaje general 1 vez) = 130
        check(ranked.first?.score == 130, "~/Proyectos debe puntuar 130 con 1 elección en \"pro\"")
    }

    // 9. Fronteras camelCase, dígito, coincidencia exacta sin extensión y recencia
    do {
        let exactFile = SearchCandidate(
            name: "SPEC.md",
            fsName: "SPEC.md",
            path: "/Users/test/docs/SPEC.md",
            isApp: false
        )
        let camelFile = SearchCandidate(
            name: "myReport2026.pdf",
            fsName: "myReport2026.pdf",
            path: "/Users/test/docs/myReport2026.pdf",
            isApp: false,
            lastUsed: fixedNow.addingTimeInterval(-10 * 86_400) // hace 10 días → +8
        )
        check(Ranker.score(candidate: exactFile, query: "spec", now: fixedNow) == 100, "Exacta sin extensión debe puntuar 100")
        check(Ranker.score(candidate: camelFile, query: "report", now: fixedNow) == 68, "Prefijo camelCase (60) + último uso 30d (8) = 68")
        check(Ranker.score(candidate: camelFile, query: "2026", now: fixedNow) == 68, "Prefijo letra→dígito (60) + último uso 30d (8) = 68")
    }

    // MARK: - UsageStore (parseo de Alfred y persistencia atómica)

    check(
        UsageStore.parseAlfredItem("features.defaultresults./Users/demo/Proyectos") == "/Users/demo/Proyectos",
        "parseAlfredItem debe extraer la ruta absoluta de features.defaultresults."
    )
    check(
        UsageStore.parseAlfredItem("features.filecache./System/Volumes/Data/Applications/Heavyweight.app") == "/Applications/Heavyweight.app",
        "parseAlfredItem debe aceptar features.filecache. y quitar el prefijo /System/Volumes/Data"
    )
    check(
        UsageStore.parseAlfredItem("features.filecache./System/Library/CoreServices/Finder.app") == "/System/Library/CoreServices/Finder.app",
        "parseAlfredItem debe aceptar features.filecache. con ruta directa"
    )
    check(
        UsageStore.parseAlfredItem("features.websearch.google") == nil,
        "parseAlfredItem debe ignorar prefijos desconocidos"
    )
    check(
        UsageStore.parseAlfredItem("features.defaultresults.relative/path") == nil,
        "parseAlfredItem debe exigir ruta absoluta que empiece con '/'"
    )

    // Migración v1 → v2 con usage.json y base SQLite de prueba en directorio temporal
    do {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lurch-migration-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let docURL = tempDir.appendingPathComponent("ProyectoDemo.txt")
        let appURL = tempDir.appendingPathComponent("HeavyweightDemo.app", isDirectory: true)
        FileManager.default.createFile(atPath: docURL.path, contents: Data())
        try? FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)

        let dbURL = tempDir.appendingPathComponent("knowledge.alfdb")
        let usageURL = tempDir.appendingPathComponent("usage.json")

        // Crear base SQLite temporal con filas defaultresults y filecache
        var db: OpaquePointer?
        let openRC = sqlite3_open(dbURL.path, &db)
        check(openRC == SQLITE_OK && db != nil, "Debe poder crear la base SQLite temporal de prueba")
        if let db {
            let schemaSQL = """
                CREATE TABLE knowledge (item TEXT, keyword TEXT, ts REAL, hidden INTEGER);
                CREATE TABLE latching (item TEXT, keyword TEXT, strong INTEGER, ts REAL);
                """
            _ = sqlite3_exec(db, schemaSQL, nil, nil, nil)

            let escapedDoc = docURL.path.replacingOccurrences(of: "'", with: "''")
            let escapedApp = appURL.path.replacingOccurrences(of: "'", with: "''")
            let insertSQL = """
                INSERT INTO knowledge (item, keyword, ts, hidden) VALUES
                    ('features.defaultresults.\(escapedDoc)', 'pro', 817500000, 0),
                    ('features.filecache./System/Volumes/Data\(escapedApp)', 'heav', 817567520, 0);
                INSERT INTO latching (item, keyword, strong, ts) VALUES
                    ('features.defaultresults.\(escapedDoc)', 'pro', 1, 817500000),
                    ('features.filecache./System/Volumes/Data\(escapedApp)', 'heav', 1, 817567520);
                """
            let execRC = sqlite3_exec(db, insertSQL, nil, nil, nil)
            check(execRC == SQLITE_OK, "Debe poder poblar la base SQLite temporal")
            sqlite3_close(db)
        }

        // Escribir usage.json formato v1 (alfredImported: true, sin alfredImportVersion)
        let v1JSON = """
        {
          "alfredImported": true,
          "byPath": {
            "\(docURL.path)": {
              "count": 1,
              "lastUsed": "2026-11-21T20:22:03Z"
            }
          },
          "byQuery": {
            "pro": {
              "\(docURL.path)": {
                "count": 1,
                "lastUsed": "2026-11-21T20:22:03Z"
              }
            }
          }
        }
        """
        try? Data(v1JSON.utf8).write(to: usageURL)

        let store = UsageStore(fileURL: usageURL, alfredDatabaseURL: dbURL)
        check(store.alfredImportVersion == 1, "Un usage.json con alfredImported=true sin versión debe leerse como v1")

        let report = store.importAlfredIfNeeded()
        check(!report.alreadyImported && report.previousVersion == 1 && report.importVersion == 2, "La migración v1→v2 debe avanzar a v2")
        check(report.importedKnowledgeRows == 1, "La migración v1→v2 debe importar solo la fila filecache de knowledge")
        check(report.importedLatchingRows == 1, "La migración v1→v2 debe importar solo la fila filecache de latching")

        let reloaded = UsageStore(fileURL: usageURL, alfredDatabaseURL: dbURL)
        check(reloaded.alfredImportVersion == 2, "alfredImportVersion=2 debe persistir en disco")
        let snap = reloaded.snapshot()
        let docPath = UsageStore.normalizePath(docURL.path)
        let appPath = UsageStore.normalizePath(appURL.path)
        check(snap.byPath[docPath]?.count == 1, "Las filas defaultresults de v1 no deben duplicarse al migrar a v2")
        check(snap.byQuery["pro"]?[docPath]?.count == 1, "El conteo byQuery de defaultresults no debe duplicarse en v2")
        check(snap.byPath[appPath]?.count == 1, "La fila filecache debe haberse importado a byPath con ruta normalizada")
        check((snap.byQuery["heav"]?[appPath]?.count ?? 0) >= 2, "La fila filecache fuerte de latching debe quedar en byQuery[\"heav\"]")

        let secondReport = reloaded.importAlfredIfNeeded()
        check(secondReport.alreadyImported, "Una segunda llamada a importAlfredIfNeeded() en v2 no debe reimportar")
    }

    do {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lurch-checks-\(UUID().uuidString)", isDirectory: true)
        let tempUsageFile = tempDir.appendingPathComponent("usage.json")
        let missingAlfredDB = tempDir.appendingPathComponent("nonexistent.alfdb")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = UsageStore(fileURL: tempUsageFile, alfredDatabaseURL: missingAlfredDB)
        store.recordSelection(query: "  Pro ", path: "/Users/test/Proyectos", date: fixedNow)
        store.recordSelection(query: "pro", path: "/Users/test/Proyectos", date: fixedNow.addingTimeInterval(60))
        store.flush()

        let reloaded = UsageStore(fileURL: tempUsageFile, alfredDatabaseURL: missingAlfredDB)
        let snap = reloaded.snapshot()
        check(snap.byQuery["pro"]?["/Users/test/Proyectos"]?.count == 2, "UsageStore debe persistir conteo por consulta normalizada")
        check(snap.byPath["/Users/test/Proyectos"]?.count == 2, "UsageStore debe persistir conteo total por ruta")

        // Elecciones desde la cuadrícula (consulta vacía o solo espacios): solo byPath, nunca byQuery (sección 13.3)
        store.recordSelection(query: "", path: "/Applications/Safari.app", date: fixedNow)
        store.recordSelection(query: "   \t ", path: "/Applications/Safari.app", date: fixedNow.addingTimeInterval(30))
        store.flush()

        let afterGrid = UsageStore(fileURL: tempUsageFile, alfredDatabaseURL: missingAlfredDB).snapshot()
        check(afterGrid.byPath["/Applications/Safari.app"]?.count == 2, "recordSelection con consulta vacía debe sumar en byPath")
        check(afterGrid.byQuery[""] == nil, "recordSelection con consulta vacía no debe crear clave vacía en byQuery")
        check(afterGrid.byQuery.count == 1 && afterGrid.byQuery["pro"] != nil, "recordSelection con consulta vacía no debe ensuciar byQuery")
    }

    // MARK: - AppGrid (sección 13.1)

    do {
        func makeApp(
            _ name: String,
            path: String? = nil,
            lastUsed: Date? = nil,
            useCount: Int? = nil
        ) -> SearchCandidate {
            let resolvedPath = path ?? "/Applications/\(name).app"
            return SearchCandidate(
                name: name,
                fsName: "\(name).app",
                path: resolvedPath,
                isApp: true,
                lastUsed: lastUsed,
                useCount: useCount
            )
        }

        // 1. Orden alfabético con tildes y mayúsculas (localizedStandardCompare) y sin datos → frecuentes vacío
        let unsortedApps = [
            makeApp("Notas"),
            makeApp("App Store"),
            makeApp("ajedrez", path: "/System/Applications/Chess.app"),
            makeApp("Éxito"),
            makeApp("Estudio"),
            makeApp("Árbol"),
        ]
        let noDataGrid = AppGrid.content(apps: unsortedApps, usage: .empty, now: fixedNow)
        check(noDataGrid.frequent.isEmpty, "AppGrid sin datos de uso debe devolver frecuentes vacío")
        check(
            noDataGrid.all.map(\.name) == ["ajedrez", "App Store", "Árbol", "Estudio", "Éxito", "Notas"],
            "AppGrid debe ordenar todas las apps con localizedStandardCompare ignorando mayúsculas y tildes"
        )

        // 2. Mezcla de fuentes (Spotlight + UsageStore): max(count) y lastUsed más reciente
        let appA = makeApp(
            "Alpha",
            lastUsed: fixedNow.addingTimeInterval(-20 * 86_400), // hace 20 días en Spotlight
            useCount: 100 // mayor en Spotlight
        )
        let appB = makeApp(
            "Beta",
            lastUsed: fixedNow.addingTimeInterval(-3_600), // hoy en Spotlight
            useCount: 2 // menor en Spotlight
        )
        let mixedUsage = UsageSnapshot(
            byQuery: [:],
            byPath: [
                // En UsageStore Alpha se abrió hoy (toma peso 1.0) pero con menos usos (toma 100 de Spotlight)
                appA.path: UsageEntry(count: 3, lastUsed: fixedNow.addingTimeInterval(-1_800)),
                // En UsageStore Beta tiene 15 usos pero hace 10 días (toma 15 de UsageStore y fecha de hoy de Spotlight)
                appB.path: UsageEntry(count: 15, lastUsed: fixedNow.addingTimeInterval(-10 * 86_400)),
            ]
        )
        let scoreA = AppGrid.frequentScore(for: appA, usage: mixedUsage, now: fixedNow)
        let scoreB = AppGrid.frequentScore(for: appB, usage: mixedUsage, now: fixedNow)
        let expectedA = log2(101.0) * 1.0
        let expectedB = log2(16.0) * 1.0
        check(abs(scoreA - expectedA) < 1e-9, "Mezcla de fuentes debe tomar max(useCount, count) y lastUsed más reciente (Alpha)")
        check(abs(scoreB - expectedB) < 1e-9, "Mezcla de fuentes debe combinar count de UsageStore con lastUsed reciente de Spotlight (Beta)")

        // 3. Peso por antigüedad: app muy usada hace un año queda bajo una usada hoy
        let oldHeavy = makeApp(
            "Antigua",
            lastUsed: fixedNow.addingTimeInterval(-365 * 86_400), // >30 días → peso 0.15
            useCount: 1_000 // log2(1001) * 0.15 ≈ 1.495
        )
        let todayLight = makeApp(
            "Hoy",
            lastUsed: fixedNow.addingTimeInterval(-3_600), // ≤1 día → peso 1.0
            useCount: 5 // log2(6) * 1.0 ≈ 2.585
        )
        let weekApp = makeApp(
            "Semana",
            lastUsed: fixedNow.addingTimeInterval(-3 * 86_400), // ≤7 días → peso 0.7
            useCount: 7 // log2(8) * 0.7 = 2.1
        )
        let monthApp = makeApp(
            "Mes",
            lastUsed: fixedNow.addingTimeInterval(-15 * 86_400), // ≤30 días → peso 0.4
            useCount: 15 // log2(16) * 0.4 = 1.6
        )
        let recencyGrid = AppGrid.content(
            apps: [oldHeavy, monthApp, weekApp, todayLight],
            usage: .empty,
            now: fixedNow
        )
        check(
            recencyGrid.frequent.map(\.name) == ["Hoy", "Semana", "Mes", "Antigua"],
            "Peso por antigüedad debe ordenar Hoy > Semana > Mes > Antigua (muy usada hace un año)"
        )

        // 4. Máximo 6 frecuentes, exclusión de propia app, puntaje 0 excluido y desempate por nombre
        let selfAppPath = "/Users/test/Applications/Lurch.app"
        let selfApp = makeApp(
            "Lurch",
            path: selfAppPath,
            lastUsed: fixedNow,
            useCount: 99_999
        )
        let zeroUseApp = makeApp("SinUso", lastUsed: fixedNow, useCount: 0)
        let noDateApp = makeApp("SinFecha", lastUsed: nil, useCount: 50)
        let tieZ = makeApp("Zeta", lastUsed: fixedNow, useCount: 10)
        let tieA = makeApp("Águila", lastUsed: fixedNow, useCount: 10)
        let extraApps = (1...6).map { idx in
            makeApp(
                "App\(idx)",
                lastUsed: fixedNow,
                useCount: 20 + idx
            )
        }
        let fullGrid = AppGrid.content(
            apps: [selfApp, zeroUseApp, noDateApp, tieZ, tieA] + extraApps,
            usage: .empty,
            now: fixedNow,
            excludingBundlePath: "/System/Volumes/Data\(selfAppPath)"
        )
        check(fullGrid.frequent.count == 6, "AppGrid debe limitar frecuentes a un máximo de 6")
        check(
            !fullGrid.all.contains { $0.path == selfAppPath } && !fullGrid.frequent.contains { $0.path == selfAppPath },
            "AppGrid debe excluir la propia app de frecuentes y de todas"
        )
        check(
            fullGrid.frequent.allSatisfy { frequentApp in fullGrid.all.contains(frequentApp) },
            "Las apps frecuentes deben seguir apareciendo en su lugar alfabético en all"
        )

        let tieAndZeroGrid = AppGrid.content(
            apps: [zeroUseApp, noDateApp, tieZ, tieA],
            usage: .empty,
            now: fixedNow
        )
        check(
            tieAndZeroGrid.frequent.map(\.name) == ["Águila", "Zeta"],
            "AppGrid debe excluir apps con puntaje 0 y desempatar frecuentes por nombre"
        )
        check(
            tieAndZeroGrid == AppGrid.content(apps: [tieA, noDateApp, zeroUseApp, tieZ], usage: .empty, now: fixedNow),
            "AppGridContent debe ser Equatable e independiente del orden de entrada"
        )
    }

    // MARK: - SpotlightQuery (escape y construcción de consultas)

    check(
        SpotlightQuery.escapeToken(#"a\b"c*d?e"#) == #"a\\b\"c\*d\?e"#,
        "escapeToken debe escapar \\, \", * y ?"
    )
    check(
        SpotlightQuery.buildStageAQuery(tokens: [#"foo"bar"#, "a*b?c\\d"]) ==
            #"kMDItemDisplayName == "foo\"bar*"cdw && kMDItemDisplayName == "a\*b\?c\\d*"cdw"#,
        "buildStageAQuery debe escapar \", *, ? y \\ correctamente"
    )
    check(
        SpotlightQuery.buildStageBQuery(tokens: [#"foo"bar"#, "a*b?c\\d"]) ==
            #"kMDItemFSName == "*foo\"bar*"cd && kMDItemFSName == "*a\*b\?c\\d*"cd"#,
        "buildStageBQuery debe escapar \", *, ? y \\ correctamente"
    )
    check(SpotlightQuery.maxCount(forQueryLength: 3) == 250, "maxCount para 3 caracteres debe ser 250")
    check(SpotlightQuery.maxCount(forQueryLength: 4) == 400, "maxCount para 4 caracteres debe ser 400")
    check(SpotlightQuery.maxCount(forQueryLength: 10) == 400, "maxCount para 10 caracteres debe ser 400")

    do {
        let googleLower = WebSearch.parse("g hola")
        check(googleLower?.provider == .google, "Debe detectar g minúscula como Google")
        check(googleLower?.query == "hola", "Debe conservar el texto en g hola")

        let googleUpper = WebSearch.parse("G Hola Mundo")
        check(googleUpper?.provider == .google, "Debe detectar G mayúscula como Google")
        check(googleUpper?.query == "Hola Mundo", "Debe conservar mayúsculas en G Hola Mundo")

        let googleSpaces = WebSearch.parse("  g    Hola   Mundo  ")
        check(googleSpaces?.provider == .google, "Debe ignorar espacios al principio, al final y repetidos tras g")
        check(googleSpaces?.query == "Hola   Mundo", "Debe conservar espacios internos en el texto")

        let claudeLower = WebSearch.parse("  c ¿qué es Swift?  ")
        check(claudeLower?.provider == .claude, "Debe detectar c minúscula con espacios externos como Claude")
        check(claudeLower?.query == "¿qué es Swift?", "Debe conservar tildes y mayúsculas en c")

        let claudeUpper = WebSearch.parse("  C   ¿Qué  es  Swift?  ")
        check(claudeUpper?.provider == .claude, "Debe detectar C mayúscula con espacios repetidos como Claude")
        check(claudeUpper?.query == "¿Qué  es  Swift?", "Debe conservar tildes, mayúsculas y espacios internos en C")

        let nonWebQueries = [
            "",
            "   ",
            "g",
            "g ",
            "g   ",
            "gmail",
            "go test",
            "google maps",
            "c",
            "c ",
            "calendario",
            "x hola",
        ]
        for query in nonWebQueries {
            check(WebSearch.parse(query) == nil, "No debe detectar \"\(query)\" como búsqueda web")
        }

        check(
            WebSearch.parse("g hola mundo")?.url.absoluteString == "https://www.google.com/search?q=hola%20mundo",
            "URL exacta para g hola mundo"
        )
        check(
            WebSearch.parse("g c++ & go #1")?.url.absoluteString == "https://www.google.com/search?q=c%2B%2B%20%26%20go%20%231",
            "URL exacta para g c++ & go #1"
        )
        check(
            WebSearch.parse("c ¿qué es?")?.url.absoluteString == "https://claude.ai/new?q=%C2%BFqu%C3%A9%20es%3F",
            "URL exacta para c ¿qué es?"
        )
        check(
            WebSearch.parse("g AZaz09-._~")?.url.absoluteString == "https://www.google.com/search?q=AZaz09-._~",
            "Los caracteres no reservados A-Za-z0-9-._~ no deben codificarse"
        )

        check(
            WebSearch.parse("g hola")?.title == "Buscar en Google «hola»",
            "Título exacto para búsqueda en Google"
        )
        check(
            WebSearch.parse("c hola")?.title == "Preguntar a Claude «hola»",
            "Título exacto para pregunta a Claude"
        )

        let reqHo = WebSearch.parse("g ho")
        let reqHola = WebSearch.parse("g hola")
        let reqClaude = WebSearch.parse("c hola")
        check(reqHo != nil && reqHola != nil && reqClaude != nil, "Debe parsear g ho, g hola y c hola")
        if let reqHo, let reqHola, let reqClaude {
            let candHo = WebSearch.candidate(for: reqHo)
            let candHola = WebSearch.candidate(for: reqHola)
            let candClaude = WebSearch.candidate(for: reqClaude)

            check(candHo.path == candHola.path, "La identidad de la fila debe ser la misma para g ho y g hola")
            check(candHola.path != candClaude.path, "La identidad de la fila debe ser distinta entre g hola y c hola")
            check(candHola.name == "Buscar en Google «hola»", "El candidato de Google debe llevar el título de la fila")
            check(candClaude.name == "Preguntar a Claude «hola»", "El candidato de Claude debe llevar el título de la fila")
            check(candHola.webSearch == reqHola, "El candidato web debe guardar la petición webSearch")
            check(!candHola.isApp, "El candidato web no debe marcarse como app")
        }

        let normalCandidate = SearchCandidate(name: "Safari", fsName: "Safari.app", path: "/Applications/Safari.app", isApp: true)
        check(normalCandidate.webSearch == nil, "SearchCandidate sin webSearch debe mantener nil por defecto")
    }

    do {
        let lowerG = InlineAutocomplete.match(typed: "g", candidateName: "Google Chrome")
        check(
            lowerG == InlineAutocompleteMatch(
                displayedText: "google Chrome",
                selectedRange: NSRange(location: 1, length: 12)
            ),
            "\"g\" con \"Google Chrome\" debe conservar \"g\" y seleccionar \"oogle Chrome\""
        )
        if let lowerG {
            let nsDisplayed = lowerG.displayedText as NSString
            check(
                nsDisplayed.substring(with: lowerG.selectedRange) == "oogle Chrome",
                "La parte seleccionada para \"g\" / \"Google Chrome\" debe ser \"oogle Chrome\""
            )
        }

        let cafePrecomposed = InlineAutocomplete.match(typed: "cafe", candidateName: "Café Mocha")
        check(
            cafePrecomposed == InlineAutocompleteMatch(
                displayedText: "cafe Mocha",
                selectedRange: NSRange(location: 4, length: 6)
            ),
            "\"cafe\" con \"Café Mocha\" debe conservar \"cafe\" y seleccionar \" Mocha\""
        )

        let cafeDecomposed = InlineAutocomplete.match(typed: "cafe", candidateName: "Cafe\u{0301} Mocha")
        check(
            cafeDecomposed == InlineAutocompleteMatch(
                displayedText: "cafe Mocha",
                selectedRange: NSRange(location: 4, length: 6)
            ),
            "\"cafe\" con \"Café Mocha\" descompuesto debe conservar \"cafe\" y seleccionar \" Mocha\""
        )

        let upperGO = InlineAutocomplete.match(typed: "GO", candidateName: "Google Chrome")
        check(
            upperGO == InlineAutocompleteMatch(
                displayedText: "GOogle Chrome",
                selectedRange: NSRange(location: 2, length: 11)
            ),
            "\"GO\" con \"Google Chrome\" debe mostrar \"GO\" + \"ogle Chrome\" seleccionado"
        )
        if let upperGO {
            let nsDisplayed = upperGO.displayedText as NSString
            check(
                nsDisplayed.substring(with: upperGO.selectedRange) == "ogle Chrome",
                "La parte seleccionada para \"GO\" / \"Google Chrome\" debe ser \"ogle Chrome\""
            )
        }

        check(
            InlineAutocomplete.match(typed: "Google Chrome", candidateName: "Google Chrome") == nil,
            "Prefijo igual al nombre completo exacto no debe devolver cola"
        )
        check(
            InlineAutocomplete.match(typed: "google chrome", candidateName: "Google Chrome") == nil,
            "Prefijo normalizado igual al nombre completo no debe devolver cola"
        )
        check(
            InlineAutocomplete.match(typed: "cafe", candidateName: "Café") == nil,
            "\"cafe\" con \"Café\" completo no debe devolver cola"
        )
        check(
            InlineAutocomplete.match(typed: "", candidateName: "Google Chrome") == nil,
            "Texto vacío no debe autocompletar"
        )
        check(
            InlineAutocomplete.match(typed: "chrome", candidateName: "Google Chrome") == nil,
            "Subcadena que no es prefijo no debe autocompletar"
        )
    }

    // MARK: - Medición de rendimiento del ranking (1 000 candidatos con caché precalculada)

    do {
        let cache = CandidateAnalysisCache()
        var synthetic: [SearchCandidate] = []
        synthetic.reserveCapacity(1_000)

        for i in 0..<1_000 {
            let isApp = i < 100
            let name: String
            let path: String
            switch i % 5 {
            case 0:
                name = "ProyectoInforme\(i).pdf"
                path = "/Users/test/Documents/2026/\(name)"
            case 1:
                name = "preview_asset_\(i).png"
                path = "/Users/test/Proyectos/web/assets/\(name)"
            case 2:
                name = "proto_handler_\(i).go"
                path = "/Users/test/go/pkg/mod/example.com/pkg/\(name)"
            case 3:
                name = isApp ? "Programa \(i)" : "NotaMensual_\(i).md"
                path = isApp ? "/Applications/Programa \(i).app" : "/Users/test/Notes/\(name)"
            default:
                name = "config_service_\(i).json"
                path = "/Users/test/Library/Caches/\(name)"
            }
            synthetic.append(
                SearchCandidate(
                    name: name,
                    fsName: name,
                    path: path,
                    isApp: isApp,
                    lastUsed: fixedNow.addingTimeInterval(-Double(i % 40) * 86_400),
                    useCount: i % 15
                )
            )
        }

        let usage = UsageSnapshot(
            byQuery: ["pro": ["/Users/test/Documents/2026/ProyectoInforme0.pdf": UsageEntry(count: 3, lastUsed: fixedNow)]],
            byPath: ["/Users/test/Documents/2026/ProyectoInforme0.pdf": UsageEntry(count: 5, lastUsed: fixedNow)]
        )

        // Calentar caché por ruta (simula el análisis precalculado en teclas sucesivas).
        _ = Ranker.rank(candidates: synthetic, query: "p", usage: usage, now: fixedNow, cache: cache)

        let iterations = 10
        let start = CFAbsoluteTimeGetCurrent()
        var lastCount = 0
        for _ in 0..<iterations {
            lastCount = Ranker.rank(candidates: synthetic, query: "pr", usage: usage, now: fixedNow, cache: cache).count
        }
        let avgMs = ((CFAbsoluteTimeGetCurrent() - start) * 1000.0) / Double(iterations)
        print(String(format: "Medición Ranker (1 000 candidatos en caché): %.2f ms promedio (%d resultados)", avgMs, lastCount))
        check(avgMs < 3.0, String(format: "Ranking de 1 000 candidatos debe tomar < 3 ms (tomó %.2f ms)", avgMs))
    }

    // MARK: - Integración SpotlightQuery ("SPEC" → docs/SPEC.md)

    do {
        let expectedPath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("docs/SPEC.md")
            .resolvingSymlinksInPath()
            .path
        let tokens = TextNormalizer.tokens("SPEC")
        let stageA = SpotlightQuery.executeStageA(tokens: tokens)
        let stageB = SpotlightQuery.executeStageB(tokens: tokens)
        let found = (stageA + stageB).contains {
            URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path == expectedPath
        }
        if found {
            print("INTEGRACIÓN OK: SpotlightQuery(\"SPEC\") encontró \(expectedPath)")
        } else {
            print("AVISO: Spotlight no devolvió \(expectedPath) para \"SPEC\" (puede no estar indexado en Spotlight)")
        }
    }

    // MARK: - Medición informativa (sin pass/fail)

    print("Mediciones SpotlightQuery (informativas):")
    for sample in ["re", "inform", "factura"] {
        let tokens = TextNormalizer.tokens(sample)

        let startA = CFAbsoluteTimeGetCurrent()
        let resultsA = SpotlightQuery.executeStageA(tokens: tokens)
        let msA = (CFAbsoluteTimeGetCurrent() - startA) * 1000.0

        let startB = CFAbsoluteTimeGetCurrent()
        let resultsB = SpotlightQuery.executeStageB(tokens: tokens)
        let msB = (CFAbsoluteTimeGetCurrent() - startB) * 1000.0

        let line = String(
            format: "  \"%@\": etapa A = %.1f ms (%d resultados), etapa B = %.1f ms (%d resultados)",
            sample, msA, resultsA.count, msB, resultsB.count
        )
        print(line)
    }
}
