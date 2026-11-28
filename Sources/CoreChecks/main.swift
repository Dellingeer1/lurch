import Foundation
import SpotlightLightCore

var totalChecks = 0
var passedChecks = 0

@MainActor
func check(_ condition: Bool, _ message: String) {
    totalChecks += 1
    if condition {
        passedChecks += 1
    } else {
        fputs("FALLO: \(message)\n", stderr)
    }
}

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
    // Base 50 (acrónimo) + 40 (app) = 90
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
    // "conf" prefijo del nombre (80) + "sist" prefijo de palabra (60) → promedio 70 + 40 app = 110
    check(byTwoTokens.first?.score == 110, "\"conf sist\" debe puntuar 110 (promedio 70 + 40 app)")

    let byOneToken = Ranker.rank(candidates: [settings], query: "configuracion", now: fixedNow)
    check(byOneToken.first?.candidate.name == "Configuración del Sistema", "\"configuracion\" debe encontrar Configuración del Sistema")
    // "configuracion" prefijo del nombre (80) + 40 app = 120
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

// 6. Fronteras camelCase, dígito, coincidencia exacta sin extensión y recencia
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

// MARK: - Integración SpotlightQuery ("SPEC" → docs/SPEC.md)

do {
    let expectedPath = "/Users/demo/Proyectos/alfred-personal/docs/SPEC.md"
    let tokens = TextNormalizer.tokens("SPEC")
    let stageA = SpotlightQuery.executeStageA(tokens: tokens)
    let stageB = SpotlightQuery.executeStageB(tokens: tokens)
    let found = (stageA + stageB).contains { $0.path == expectedPath }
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

print("\(passedChecks)/\(totalChecks) OK")
if passedChecks != totalChecks {
    exit(1)
}
