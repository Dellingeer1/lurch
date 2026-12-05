import ClipboardCore
import Foundation

/// Pruebas unitarias de `ClipboardCore` (sección 11 de docs/CLIPBOARD.md).
@MainActor
func runClipboardChecks() {
    let baseDate = Date(timeIntervalSince1970: 1_796_482_800) // 2026-12-05 15:00:00 UTC

    // MARK: - 1. Duplicados (texto, rutas e imagen por SHA-256)

    do {
        var history = ClipHistory()
        let t1 = baseDate
        let t2 = baseDate.addingTimeInterval(60)
        let t3 = baseDate.addingTimeInterval(120)

        let firstText = ClipEntry(
            kind: .text("hola mundo"),
            sourceAppBundleID: "com.apple.Safari",
            sourceAppName: "Safari",
            firstCopiedAt: t1
        )
        let secondText = ClipEntry(
            kind: .text("otro texto"),
            sourceAppBundleID: "com.apple.Notes",
            sourceAppName: "Notas",
            firstCopiedAt: t2
        )
        let duplicateText = ClipEntry(
            kind: .text("hola mundo"),
            sourceAppBundleID: "com.apple.Terminal",
            sourceAppName: "Terminal",
            firstCopiedAt: t3
        )

        history.add(firstText, now: t1)
        history.add(secondText, now: t2)
        let dupResult = history.add(duplicateText, now: t3)

        check(dupResult.wasDuplicate, "Copiar el mismo texto debe detectarse como duplicado")
        check(history.count == 2, "Duplicado de texto no debe agregar una entrada nueva")
        check(history.entries[0].id == firstText.id, "Duplicado de texto debe subir al primer lugar conservando su id")
        check(history.entries[0].copyCount == 2, "Duplicado de texto debe sumar una copia (copyCount == 2)")
        check(history.entries[0].firstCopiedAt == t1, "Duplicado debe conservar firstCopiedAt")
        check(history.entries[0].lastCopiedAt == t3, "Duplicado debe actualizar lastCopiedAt")

        // Rutas exactas
        let files1 = ClipEntry(kind: .files(["/tmp/a.pdf", "/tmp/b.png"]), firstCopiedAt: t1)
        let filesDifferentOrder = ClipEntry(kind: .files(["/tmp/b.png", "/tmp/a.pdf"]), firstCopiedAt: t2)
        let filesDup = ClipEntry(kind: .files(["/tmp/a.pdf", "/tmp/b.png"]), firstCopiedAt: t3)

        var filesHistory = ClipHistory()
        filesHistory.add(files1, now: t1)
        filesHistory.add(filesDifferentOrder, now: t2)
        let filesDupRes = filesHistory.add(filesDup, now: t3)

        check(filesDupRes.wasDuplicate, "La lista exacta de rutas debe detectarse como duplicado")
        check(filesHistory.count == 2, "Rutas en distinto orden no son duplicado; la lista exacta sí")
        check(filesHistory.entries[0].id == files1.id, "Duplicado de rutas debe conservar su id y subir al inicio")
        check(filesHistory.entries[0].copyCount == 2, "Duplicado de rutas debe sumar una copia")

        // Imagen por SHA-256
        let pngBytesA = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4])
        let pngBytesB = Data([0x89, 0x50, 0x4E, 0x47, 5, 6, 7, 8])
        let hashA = ClipHashing.sha256Hex(of: pngBytesA)
        let hashB = ClipHashing.sha256Hex(of: pngBytesB)
        check(hashA == ClipHashing.sha256Hex(of: pngBytesA) && hashA.count == 64, "SHA-256 debe ser determinista de 64 hex")
        check(hashA != hashB, "Distintos bytes PNG deben producir distinto SHA-256")

        let img1 = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "one.png", pixelWidth: 100, pixelHeight: 50, byteSize: pngBytesA.count, sha256: hashA)),
            firstCopiedAt: t1
        )
        let img2 = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "two.png", pixelWidth: 200, pixelHeight: 100, byteSize: pngBytesB.count, sha256: hashB)),
            firstCopiedAt: t2
        )
        let img1Dup = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "three.png", pixelWidth: 100, pixelHeight: 50, byteSize: pngBytesA.count, sha256: hashA)),
            firstCopiedAt: t3
        )

        var imgHistory = ClipHistory()
        imgHistory.add(img1, now: t1)
        imgHistory.add(img2, now: t2)
        let imgDupRes = imgHistory.add(img1Dup, now: t3)

        check(imgDupRes.wasDuplicate, "Imagen con el mismo SHA-256 debe detectarse como duplicado")
        check(imgHistory.count == 2, "Duplicado de imagen no debe crear nueva entrada")
        check(imgHistory.entries[0].id == img1.id, "Duplicado de imagen debe conservar su id original")
        check(imgHistory.entries[0].imageFileName == "one.png", "Duplicado de imagen debe conservar el nombre de archivo PNG original")
        check(imgHistory.entries[0].copyCount == 2, "Duplicado de imagen debe sumar una copia")

        // promote y remove
        let t4 = baseDate.addingTimeInterval(180)
        let promoted = imgHistory.promote(id: img2.id, at: t4)
        check(promoted?.entry.id == img2.id && promoted?.entry.copyCount == 2, "promote debe incrementar copyCount")
        check(imgHistory.entries[0].id == img2.id, "promote debe mover la entrada al primer lugar")
        let deleted = imgHistory.remove(id: img1.id)
        check(deleted?.id == img1.id && deleted?.imageFileName == "one.png", "remove(id:) debe devolver la entrada borrada para eliminar su PNG")
        check(imgHistory.count == 1, "Tras remove(id:) debe quedar una entrada")
    }

    // MARK: - 2. Límites (1000 elementos, 100 imágenes, 20 MB de texto) y devolución de borrados

    do {
        // 2a. Máximo 1000 elementos
        var history = ClipHistory()
        var oldestID: UUID?
        var removedTotal: [ClipEntry] = []
        for i in 0..<1_005 {
            let date = baseDate.addingTimeInterval(TimeInterval(i))
            let entry = ClipEntry(kind: .text("item-\(i)"), firstCopiedAt: date)
            if i == 0 { oldestID = entry.id }
            let result = history.add(entry, retention: .ninetyDays, now: date)
            removedTotal.append(contentsOf: result.removed)
        }
        check(history.count == 1_000, "El historial debe recortarse a un máximo de 1000 elementos")
        check(removedTotal.count == 5, "Al insertar 1005 elementos deben devolverse exactamente 5 borrados")
        check(removedTotal.first?.id == oldestID, "El primer elemento borrado por límite total debe ser el más viejo")

        // 2b. Máximo 100 imágenes: borra la imagen más vieja aunque haya textos más viejos
        var imageLimitHistory = ClipHistory()
        let oldText1 = ClipEntry(kind: .text("texto muy viejo 1"), firstCopiedAt: baseDate)
        let oldText2 = ClipEntry(kind: .text("texto muy viejo 2"), firstCopiedAt: baseDate.addingTimeInterval(1))
        imageLimitHistory.add(oldText1, retention: .ninetyDays, now: baseDate.addingTimeInterval(1))
        imageLimitHistory.add(oldText2, retention: .ninetyDays, now: baseDate.addingTimeInterval(1))

        var oldestImageID: UUID?
        var removedImages: [ClipEntry] = []
        for i in 0..<101 {
            let date = baseDate.addingTimeInterval(TimeInterval(10 + i))
            let info = ClipImageInfo(
                fileName: "img-\(i).png",
                pixelWidth: 100,
                pixelHeight: 100,
                byteSize: 1024,
                sha256: "hash-\(i)"
            )
            let entry = ClipEntry(kind: .image(info), firstCopiedAt: date)
            if i == 0 { oldestImageID = entry.id }
            let res = imageLimitHistory.add(entry, retention: .ninetyDays, now: date)
            removedImages.append(contentsOf: res.removed)
        }
        let remainingImageCount = imageLimitHistory.entries.filter(\.isImage).count
        check(remainingImageCount == 100, "El historial debe conservar exactamente 100 imágenes")
        check(removedImages.count == 1 && removedImages[0].id == oldestImageID, "Al pasarse de 100 imágenes debe borrarse y devolverse la imagen más vieja")
        check(
            imageLimitHistory.entries.contains(where: { $0.id == oldText1.id })
                && imageLimitHistory.entries.contains(where: { $0.id == oldText2.id }),
            "Los textos más viejos que las imágenes NO deben borrarse por el límite de 100 imágenes"
        )

        // 2c. Máximo 20 MB de texto total (20 * 1024 * 1024 = 20_971_520 bytes)
        var textLimitHistory = ClipHistory()
        let keptImage = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "keep.png", pixelWidth: 10, pixelHeight: 10, byteSize: 500, sha256: "keep-hash")),
            firstCopiedAt: baseDate
        )
        textLimitHistory.add(keptImage, retention: .ninetyDays, now: baseDate)

        // 41 bloques de 512 KB exactos = 20.5 MB (> 20 MB): debe borrarse el texto más viejo y quedar 40 bloques = 20 MB.
        let chunk512KB = String(repeating: "x", count: 512 * 1024 - 8)
        var oldestTextID: UUID?
        var removedByTextLimit: [ClipEntry] = []
        for i in 0..<41 {
            let date = baseDate.addingTimeInterval(TimeInterval(10 + i))
            let payload = String(format: "%08d", i) + chunk512KB // exactamente 512 * 1024 bytes UTF-8
            let entry = ClipEntry(kind: .text(payload), firstCopiedAt: date)
            if i == 0 { oldestTextID = entry.id }
            let res = textLimitHistory.add(entry, retention: .ninetyDays, now: date)
            removedByTextLimit.append(contentsOf: res.removed)
        }
        let totalTextBytes = textLimitHistory.entries.reduce(0) { $0 + $1.textByteCount }
        check(totalTextBytes <= ClipHistory.defaultMaxTotalTextBytes, "El total de bytes de texto no debe superar 20 MB")
        check(removedByTextLimit.count == 1 && removedByTextLimit[0].id == oldestTextID, "Al pasar de 20 MB debe borrarse y devolverse el texto más viejo")
        check(textLimitHistory.entries.contains(where: { $0.id == keptImage.id }), "El límite de 20 MB de texto no debe borrar imágenes más viejas")
    }

    // MARK: - 3. Vencimiento con cada plazo (1, 7, 30 y 90 días) por fecha de última copia

    do {
        check(ClipRetention(days: 1) == .oneDay, "ClipRetention(days: 1) debe ser .oneDay")
        check(ClipRetention(days: 7) == .sevenDays, "ClipRetention(days: 7) debe ser .sevenDays")
        check(ClipRetention(days: 30) == .thirtyDays, "ClipRetention(days: 30) debe ser .thirtyDays")
        check(ClipRetention(days: 90) == .ninetyDays, "ClipRetention(days: 90) debe ser .ninetyDays")
        check(ClipRetention(days: 15) == .thirtyDays, "Un plazo desconocido debe contar como 30 días")

        let now = baseDate
        for retention in ClipRetention.allCases {
            let expiredDate = now.addingTimeInterval(-(retention.timeInterval + 1))
            let freshDate = now.addingTimeInterval(-(retention.timeInterval - 60))
            // Primera copia muy vieja (hace 200 días), pero última copia dentro del plazo → NO debe vencer.
            let veryOldFirstCopy = now.addingTimeInterval(-200 * 86_400)

            let expiredEntry = ClipEntry(kind: .text("vencido-\(retention.rawValue)"), firstCopiedAt: expiredDate)
            let freshEntry = ClipEntry(kind: .text("vigente-\(retention.rawValue)"), firstCopiedAt: freshDate)
            let refreshedEntry = ClipEntry(
                kind: .text("refrescado-\(retention.rawValue)"),
                firstCopiedAt: veryOldFirstCopy,
                lastCopiedAt: freshDate,
                copyCount: 3
            )

            var history = ClipHistory(entries: [expiredEntry, freshEntry, refreshedEntry])
            let removed = history.prune(retention: retention, now: now)

            check(removed.count == 1 && removed[0].id == expiredEntry.id, "Plazo \(retention.rawValue) días debe borrar solo lo vencido según lastCopiedAt")
            check(history.entries.contains(where: { $0.id == freshEntry.id }), "Plazo \(retention.rawValue) días debe conservar entradas dentro del plazo")
            check(history.entries.contains(where: { $0.id == refreshedEntry.id }), "Plazo \(retention.rawValue) días debe usar lastCopiedAt y no firstCopiedAt")
        }
    }

    // MARK: - 4. Filtro (tildes, mayúsculas, orden de palabras, texto/rutas/app, recencia y 10 000 caracteres)

    do {
        let e1 = ClipEntry(
            kind: .text("Café con leche y Medialunas"),
            sourceAppBundleID: "com.apple.Notes",
            sourceAppName: "Notas",
            firstCopiedAt: baseDate
        )
        let e2 = ClipEntry(
            kind: .files(["/Users/demo/Documentos/Factura_Árbol_2026.pdf"]),
            sourceAppBundleID: "com.apple.finder",
            sourceAppName: "Finder",
            firstCopiedAt: baseDate.addingTimeInterval(60)
        )
        let e3 = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "cap.png", pixelWidth: 800, pixelHeight: 600, byteSize: 4096, sha256: "abc")),
            sourceAppBundleID: "com.apple.Preview",
            sourceAppName: "Vista Previa",
            firstCopiedAt: baseDate.addingTimeInterval(120)
        )
        let e4 = ClipEntry(
            kind: .text("Café frío en la oficina"),
            sourceAppBundleID: "com.apple.Safari",
            sourceAppName: "Safari",
            firstCopiedAt: baseDate.addingTimeInterval(180)
        )
        // Texto largo (> 10 000 caracteres): palabra dentro de 10 000 sí aparece; después de 10 000 no.
        let longText = String(repeating: "a", count: 5_000)
            + " VISIBLE_EN_PREFIX "
            + String(repeating: "b", count: 5_100)
            + " OCULTA_DESPUES_DE_DIEZ_MIL"
        let e5 = ClipEntry(
            kind: .text(longText),
            sourceAppBundleID: "com.apple.TextEdit",
            sourceAppName: "TextEdit",
            firstCopiedAt: baseDate.addingTimeInterval(240)
        )

        let history = ClipHistory(entries: [e1, e2, e3, e4, e5])

        let emptyFilter = history.filter(query: "   ")
        check(emptyFilter.count == 5 && emptyFilter[0].id == e5.id, "Filtro vacío debe devolver todo ordenado del más reciente al más antiguo")

        let cafeResults = history.filter(query: "CAFE")
        check(cafeResults.map(\.id) == [e4.id, e1.id], "Filtro sin mayúsculas ni tildes debe devolver coincidencias por recencia")

        let multiWordResults = history.filter(query: "medialunas CAFE notas")
        check(multiWordResults.map(\.id) == [e1.id], "Filtro debe exigir todas las palabras en cualquier orden combinando texto y app")

        let missingWordResults = history.filter(query: "cafe inexistente")
        check(missingWordResults.isEmpty, "Si falta alguna palabra el filtro no debe devolver resultados")

        let fileResults = history.filter(query: "arbol finder factura")
        check(fileResults.map(\.id) == [e2.id], "Filtro debe buscar dentro de rutas y nombre de app")

        let imageByAppResults = history.filter(query: "previa vista")
        check(imageByAppResults.map(\.id) == [e3.id], "Filtro debe encontrar imágenes por el nombre de la app de origen")

        let prefixMatch = history.filter(query: "visible_en_prefix")
        check(prefixMatch.map(\.id) == [e5.id], "Filtro debe encontrar palabras dentro de los primeros 10 000 caracteres")

        let beyondLimit = history.filter(query: "oculta_despues_de_diez_mil")
        check(beyondLimit.isEmpty, "Filtro NO debe buscar más allá de los primeros 10 000 caracteres")

        let longEntryByApp = history.filter(query: "textedit")
        check(longEntryByApp.map(\.id) == [e5.id], "El nombre de la app debe seguir siendo buscable en textos de más de 10 000 caracteres")

        // Medición informativa de filtrado sobre 1000 elementos (meta < 5 ms por tecla).
        var largeEntries: [ClipEntry] = []
        largeEntries.reserveCapacity(1_000)
        for i in 0..<1_000 {
            largeEntries.append(
                ClipEntry(
                    kind: .text("Elemento de prueba número \(i) con documentación técnica y café"),
                    sourceAppName: i.isMultiple(of: 2) ? "Safari" : "Terminal",
                    firstCopiedAt: baseDate.addingTimeInterval(TimeInterval(i))
                )
            )
        }
        let largeHistory = ClipHistory(entries: largeEntries)
        let start = CFAbsoluteTimeGetCurrent()
        let benchmarkMatches = largeHistory.filter(query: "cafe safari 99")
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        check(!benchmarkMatches.isEmpty, "Filtro sobre 1000 elementos debe devolver coincidencias esperadas")
        print(String(format: "Medición ClipHistory.filter (1 000 elementos): %.2f ms (%d resultados)", elapsedMs, benchmarkMatches.count))
    }

    // MARK: - 5. Política de captura (sección 3)

    do {
        // Cada tipo privado se ignora
        let expectedPrivateTypes = [
            "org.nspasteboard.ConcealedType",
            "org.nspasteboard.TransientType",
            "org.nspasteboard.AutoGeneratedType",
            "com.agilebits.onepassword",
            "de.petermaurer.TransientPasteboardType",
        ]
        for privateType in expectedPrivateTypes {
            let snapshot = PasteboardSnapshot(
                pasteboardTypes: ["public.utf8-plain-text", privateType],
                text: "secreto-123",
                sourceAppBundleID: "com.apple.Safari",
                sourceAppName: "Safari"
            )
            let decision = ClipCapturePolicy.evaluate(snapshot)
            check(decision == .ignore(.privatePasteboardType(privateType)), "Tipo privado \(privateType) debe ignorarse")
        }

        // Cada app excluida se ignora
        let expectedExcludedApps = [
            "com.apple.Passwords",
            "com.apple.keychainaccess",
            "com.1password.1password",
            "com.agilebits.onepassword7",
            "com.bitwarden.desktop",
            "org.keepassxc.keepassxc",
        ]
        for bundleID in expectedExcludedApps {
            let snapshot = PasteboardSnapshot(
                pasteboardTypes: ["public.utf8-plain-text"],
                text: "clave-maestra",
                sourceAppBundleID: bundleID,
                sourceAppName: "Gestor"
            )
            let decision = ClipCapturePolicy.evaluate(snapshot)
            check(decision == .ignore(.excludedApp(bundleID)), "App excluida \(bundleID) debe ignorarse")
        }

        // Prioridad: archivos ganan a texto e imagen
        let filesWin = ClipCapturePolicy.evaluate(
            PasteboardSnapshot(
                pasteboardTypes: ["public.file-url", "public.utf8-plain-text", "public.png"],
                text: "a.pdf",
                filePaths: ["/tmp/a.pdf"],
                imageByteCount: 2048,
                sourceAppBundleID: "com.apple.finder"
            )
        )
        check(filesWin == .capture(.files(["/tmp/a.pdf"])), "Archivos deben ganar sobre texto e imagen")

        // Prioridad: texto gana a imagen (caso Excel/Numbers/Keynote)
        let textWins = ClipCapturePolicy.evaluate(
            PasteboardSnapshot(
                pasteboardTypes: ["public.utf8-plain-text", "public.tiff"],
                text: "A1\tB1",
                imageByteCount: 4096,
                sourceAppBundleID: "com.apple.iWork.Numbers"
            )
        )
        check(textWins == .capture(.text("A1\tB1")), "Texto debe ganar sobre imagen")

        // Imagen cuando no hay archivos ni texto
        let imageCaptured = ClipCapturePolicy.evaluate(
            PasteboardSnapshot(
                pasteboardTypes: ["public.png"],
                imageByteCount: 1024
            )
        )
        check(imageCaptured == .capture(.image), "Imagen válida sin archivos ni texto debe capturarse")

        // Texto vacío o solo espacios/saltos se ignora
        check(
            ClipCapturePolicy.evaluate(PasteboardSnapshot(text: "")) == .ignore(.emptyContent),
            "Texto vacío debe ignorarse"
        )
        check(
            ClipCapturePolicy.evaluate(PasteboardSnapshot(text: "   \n\t \r\n ")) == .ignore(.emptyContent),
            "Texto solo con espacios y saltos de línea debe ignorarse"
        )

        // Límite de 512 KB en UTF-8 para texto
        let exact512KB = String(repeating: "a", count: 512 * 1024)
        let over512KB = exact512KB + "a"
        check(
            ClipCapturePolicy.evaluate(PasteboardSnapshot(text: exact512KB)) == .capture(.text(exact512KB)),
            "Texto de exactamente 512 KB debe capturarse"
        )
        check(
            ClipCapturePolicy.evaluate(PasteboardSnapshot(text: over512KB)) == .ignore(.textTooLarge(byteCount: 512 * 1024 + 1)),
            "Texto de más de 512 KB debe ignorarse"
        )

        // Texto multibyte UTF-8 que excede 512 KB en bytes aunque tenga menos caracteres
        let multibyteOver512KB = String(repeating: "á", count: 300_000) // 600 000 bytes UTF-8
        check(
            ClipCapturePolicy.evaluate(PasteboardSnapshot(text: multibyteOver512KB))
                == .ignore(.textTooLarge(byteCount: 600_000)),
            "El límite de 512 KB debe medirse en bytes UTF-8"
        )

        // Límite de 50 MB para imagen
        let exact50MB = 50 * 1024 * 1024
        check(
            ClipCapturePolicy.evaluate(PasteboardSnapshot(imageByteCount: exact50MB)) == .capture(.image),
            "Imagen de exactamente 50 MB debe capturarse"
        )
        check(
            ClipCapturePolicy.evaluate(PasteboardSnapshot(imageByteCount: exact50MB + 1))
                == .ignore(.imageTooLarge(byteCount: exact50MB + 1)),
            "Imagen de más de 50 MB debe ignorarse"
        )
    }

    // MARK: - 6. Formato (título, subtítulo, pie y tiempos relativos con fecha y TZ fijas)

    do {
        // Título de fila: texto (primera línea no vacía, espacios colapsados, corte a 200 caracteres)
        let multilineEntry = ClipEntry(
            kind: .text("\n   \n  Hola   \t  mundo   cruel  \nSegunda línea"),
            firstCopiedAt: baseDate
        )
        check(ClipFormatter.rowTitle(for: multilineEntry) == "Hola mundo cruel", "rowTitle debe tomar la primera línea no vacía y colapsar espacios")

        let longLine = String(repeating: "z", count: 250)
        let longTitle = ClipFormatter.rowTitle(for: ClipEntry(kind: .text(longLine), firstCopiedAt: baseDate))
        check(longTitle.count == 200 && longTitle == String(repeating: "z", count: 200), "rowTitle debe cortar a 200 caracteres como máximo")

        // Título de fila: imagen y archivos
        let imgEntry = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "a.png", pixelWidth: 1920, pixelHeight: 1080, byteSize: 2_411_725, sha256: "h")),
            sourceAppName: "Safari",
            firstCopiedAt: baseDate
        )
        check(ClipFormatter.rowTitle(for: imgEntry) == "Imagen 1920 × 1080", "rowTitle de imagen debe ser 'Imagen 1920 × 1080'")

        let oneFileEntry = ClipEntry(kind: .files(["/Users/demo/informe.pdf"]), sourceAppName: "Finder", firstCopiedAt: baseDate)
        check(ClipFormatter.rowTitle(for: oneFileEntry) == "informe.pdf", "rowTitle de 1 archivo debe ser su nombre")

        let twoFilesEntry = ClipEntry(kind: .files(["/tmp/a.pdf", "/tmp/b.png"]), sourceAppName: "Finder", firstCopiedAt: baseDate)
        check(ClipFormatter.rowTitle(for: twoFilesEntry) == "2 archivos: a.pdf, b.png", "rowTitle de 2 archivos debe listar ambos")

        let threeFilesEntry = ClipEntry(kind: .files(["/tmp/a.pdf", "/tmp/b.png", "/tmp/c.txt"]), sourceAppName: "Finder", firstCopiedAt: baseDate)
        check(ClipFormatter.rowTitle(for: threeFilesEntry) == "3 archivos: a.pdf, b.png…", "rowTitle de 3 archivos debe ser '3 archivos: a.pdf, b.png…'")

        // Tiempos relativos con fecha, calendario y zona horaria fijas (UTC-3, Santiago verano)
        let tz = TimeZone(secondsFromGMT: -3 * 3_600)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz

        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
            cal.date(from: DateComponents(timeZone: tz, year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
        }

        let fixedNow = makeDate(2026, 12, 5, 14, 0, 0)

        check(
            ClipFormatter.relativeTime(from: makeDate(2026, 12, 5, 13, 59, 30), now: fixedNow, calendar: cal, timeZone: tz) == "ahora",
            "Menos de 1 minuto debe mostrarse como 'ahora'"
        )
        check(
            ClipFormatter.relativeTime(from: makeDate(2026, 12, 5, 13, 55, 0), now: fixedNow, calendar: cal, timeZone: tz) == "hace 5 min",
            "5 minutos atrás debe mostrarse como 'hace 5 min'"
        )
        check(
            ClipFormatter.relativeTime(from: makeDate(2026, 12, 5, 12, 0, 0), now: fixedNow, calendar: cal, timeZone: tz) == "hace 2 h",
            "2 horas atrás el mismo día debe mostrarse como 'hace 2 h'"
        )
        check(
            ClipFormatter.relativeTime(from: makeDate(2026, 12, 4, 18, 0, 0), now: fixedNow, calendar: cal, timeZone: tz) == "ayer",
            "El día anterior en la zona horaria dada debe mostrarse como 'ayer'"
        )
        check(
            ClipFormatter.relativeTime(from: makeDate(2026, 12, 2, 10, 0, 0), now: fixedNow, calendar: cal, timeZone: tz) == "hace 3 días",
            "3 días atrás debe mostrarse como 'hace 3 días'"
        )
        check(
            ClipFormatter.relativeTime(from: makeDate(2026, 11, 20, 10, 0, 0), now: fixedNow, calendar: cal, timeZone: tz) == "20 nov",
            "Más de una semana en el mismo año debe mostrarse como fecha corta '20 nov'"
        )
        check(
            ClipFormatter.relativeTime(from: makeDate(2025, 10, 15, 10, 0, 0), now: fixedNow, calendar: cal, timeZone: tz) == "15 oct 2025",
            "Año anterior debe incluir el año en la fecha corta '15 oct 2025'"
        )

        // Sensibilidad a la zona horaria al cruzar la medianoche
        let utc = TimeZone(secondsFromGMT: 0)!
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = utc
        let utcNow = utcCal.date(from: DateComponents(timeZone: utc, year: 2026, month: 12, day: 5, hour: 1, minute: 0))!
        let utcEarlier = utcCal.date(from: DateComponents(timeZone: utc, year: 2026, month: 12, day: 4, hour: 22, minute: 0))!
        check(
            ClipFormatter.relativeTime(from: utcEarlier, now: utcNow, calendar: utcCal, timeZone: utc) == "ayer",
            "En UTC (01:00 vs 22:00 del día previo) debe mostrarse como 'ayer'"
        )
        check(
            ClipFormatter.relativeTime(from: utcEarlier, now: utcNow, calendar: utcCal, timeZone: tz) == "hace 3 h",
            "En UTC-3 (ambas el mismo día: 22:00 vs 19:00) debe mostrarse como 'hace 3 h'"
        )

        // Subtítulo y pie de vista previa
        let fiveMinAgo = makeDate(2026, 12, 5, 13, 55, 0)
        let safariText = ClipEntry(
            kind: .text("uno\ndos\ntres"),
            sourceAppName: "Safari",
            firstCopiedAt: fiveMinAgo,
            lastCopiedAt: fiveMinAgo,
            copyCount: 3
        )
        check(
            ClipFormatter.rowSubtitle(for: safariText, now: fixedNow, calendar: cal, timeZone: tz) == "Safari · hace 5 min",
            "rowSubtitle debe formatear 'Safari · hace 5 min'"
        )
        check(
            ClipFormatter.previewFooter(for: safariText, now: fixedNow, calendar: cal, timeZone: tz)
                == "Safari · hace 5 min · 12 caracteres · 3 líneas · copiado 3 veces",
            "previewFooter de texto debe incluir app, tiempo, caracteres, líneas y veces"
        )

        let safariImage = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "x.png", pixelWidth: 1920, pixelHeight: 1080, byteSize: 2_411_725, sha256: "h")),
            sourceAppName: "Safari",
            firstCopiedAt: fiveMinAgo,
            lastCopiedAt: fiveMinAgo,
            copyCount: 1
        )
        check(
            ClipFormatter.previewFooter(for: safariImage, now: fixedNow, calendar: cal, timeZone: tz)
                == "Safari · hace 5 min · 1920 × 1080 px · 2,3 MB",
            "previewFooter de imagen debe mostrar dimensiones y tamaño con coma decimal sin 'copiado N veces' si copyCount == 1"
        )

        let finderFiles = ClipEntry(
            kind: .files(["/tmp/a", "/tmp/b", "/tmp/c"]),
            sourceAppName: "Finder",
            firstCopiedAt: fiveMinAgo,
            lastCopiedAt: fiveMinAgo,
            copyCount: 2
        )
        check(
            ClipFormatter.previewFooter(for: finderFiles, now: fixedNow, calendar: cal, timeZone: tz)
                == "Finder · hace 5 min · 3 archivos · copiado 2 veces",
            "previewFooter de archivos debe mostrar cantidad de archivos y veces"
        )

        // Corte de vista previa a 20 000 caracteres con "…"
        let text20001 = String(repeating: "a", count: 20_001)
        let preview = ClipFormatter.previewText(for: text20001)
        check(preview.count == 20_001 && preview.hasSuffix("…"), "previewText debe cortar a 20 000 caracteres y agregar '…'")
    }

    // MARK: - 7. Disco (guardar/cargar, permisos 0700/0600, JSON dañado, huérfanos y PNG faltantes)

    do {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("spotlight-light-clipchecks-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // 7a. Guardar y cargar da lo mismo + permisos 0700 y 0600 + formato {"version":1,"entries":[...]}
        let storeDir = tempRoot.appendingPathComponent("roundtrip", isDirectory: true)
        let store = ClipStore(directoryURL: storeDir)

        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 42, 43])
        let imgID = UUID()
        let imgFileName = store.imageFileName(for: imgID)
        do {
            try store.saveImage(data: pngBytes, fileName: imgFileName)
        } catch {
            check(false, "saveImage no debe fallar: \(error)")
        }

        let savedEntries = [
            ClipEntry(
                kind: .text("Texto guardado con tildes áéíóú"),
                sourceAppBundleID: "com.apple.Safari",
                sourceAppName: "Safari",
                firstCopiedAt: baseDate,
                lastCopiedAt: baseDate.addingTimeInterval(30),
                copyCount: 2
            ),
            ClipEntry(
                kind: .files(["/tmp/doc1.pdf", "/tmp/doc2.png"]),
                sourceAppBundleID: "com.apple.finder",
                sourceAppName: "Finder",
                firstCopiedAt: baseDate.addingTimeInterval(-10)
            ),
            ClipEntry(
                id: imgID,
                kind: .image(
                    ClipImageInfo(
                        fileName: imgFileName,
                        pixelWidth: 640,
                        pixelHeight: 480,
                        byteSize: pngBytes.count,
                        sha256: ClipHashing.sha256Hex(of: pngBytes)
                    )
                ),
                sourceAppBundleID: "com.apple.Preview",
                sourceAppName: "Vista Previa",
                firstCopiedAt: baseDate.addingTimeInterval(-20)
            ),
        ]

        do {
            try store.save(entries: savedEntries)
        } catch {
            check(false, "save(entries:) no debe fallar: \(error)")
        }

        // Comprobar envoltorio {"version":1,"entries":[...]}
        if let rawJSON = try? Data(contentsOf: store.historyFileURL),
           let jsonObject = try? JSONSerialization.jsonObject(with: rawJSON) as? [String: Any] {
            check((jsonObject["version"] as? Int) == 1, "history.json debe tener version == 1")
            check((jsonObject["entries"] as? [Any])?.count == 3, "history.json debe tener el arreglo 'entries'")
        } else {
            check(false, "history.json debe ser un objeto JSON válido")
        }

        // Comprobar permisos POSIX 0700 en carpetas y 0600 en archivos
        let dirPerm = (try? fm.attributesOfItem(atPath: store.directoryURL.path)[.posixPermissions] as? Int) ?? -1
        let imgDirPerm = (try? fm.attributesOfItem(atPath: store.imagesDirectoryURL.path)[.posixPermissions] as? Int) ?? -1
        let jsonPerm = (try? fm.attributesOfItem(atPath: store.historyFileURL.path)[.posixPermissions] as? Int) ?? -1
        let pngPerm = (try? fm.attributesOfItem(atPath: store.imageURL(forFileName: imgFileName).path)[.posixPermissions] as? Int) ?? -1

        check(dirPerm == 0o700, "La carpeta del historial debe tener permisos 0700 (obtenido: \(String(dirPerm, radix: 8)))")
        check(imgDirPerm == 0o700, "La carpeta images/ debe tener permisos 0700 (obtenido: \(String(imgDirPerm, radix: 8)))")
        check(jsonPerm == 0o600, "history.json debe tener permisos 0600 (obtenido: \(String(jsonPerm, radix: 8)))")
        check(pngPerm == 0o600, "El archivo PNG debe tener permisos 0600 (obtenido: \(String(pngPerm, radix: 8)))")

        let loadResult = store.load(now: baseDate)
        check(loadResult.corruptedBackupURL == nil, "Carga válida no debe reportar JSON dañado")
        check(loadResult.entries == savedEntries, "Guardar y cargar debe devolver exactamente las mismas entradas")
        check((try? store.loadImageData(fileName: imgFileName)) == pngBytes, "Los datos del PNG cargado deben coincidir con los guardados")

        // 7b. PNG huérfanos borrados y entradas sin PNG descartadas
        let orphanName = "huerfano.png"
        _ = try? store.saveImage(data: Data([1, 2, 3]), fileName: orphanName)
        let missingImgEntry = ClipEntry(
            kind: .image(ClipImageInfo(fileName: "no-existe.png", pixelWidth: 10, pixelHeight: 10, byteSize: 10, sha256: "missing")),
            firstCopiedAt: baseDate.addingTimeInterval(-30)
        )
        try? store.save(entries: savedEntries + [missingImgEntry])

        let reconciled = store.load(now: baseDate)
        check(reconciled.entries == savedEntries, "Al cargar se deben descartar entradas de imagen cuyo PNG no existe")
        check(reconciled.discardedMissingImageEntryCount == 1, "Debe reportarse 1 entrada descartada por PNG faltante")
        check(reconciled.removedOrphanImageFiles == [orphanName], "Al cargar deben borrarse y reportarse los PNG huérfanos")
        check(!fm.fileExists(atPath: store.imageURL(forFileName: orphanName).path), "El archivo PNG huérfano debe haber sido borrado del disco")
        check(fm.fileExists(atPath: store.imageURL(forFileName: imgFileName).path), "El PNG referenciado debe seguir existiendo en disco")

        // 7c. JSON dañado → historial vacío y archivo renombrado a history-dañado-<fecha>.json
        let corruptDir = tempRoot.appendingPathComponent("corrupt", isDirectory: true)
        let corruptStore = ClipStore(directoryURL: corruptDir)
        try? fm.createDirectory(at: corruptDir, withIntermediateDirectories: true)
        try? Data("{ esto no es json válido".utf8).write(to: corruptStore.historyFileURL)

        let corruptResult = corruptStore.load(now: baseDate)
        check(corruptResult.entries.isEmpty, "Con JSON dañado, load debe devolver historial vacío")
        check(!fm.fileExists(atPath: corruptStore.historyFileURL.path), "El history.json dañado debe haberse movido")
        if let backupURL = corruptResult.corruptedBackupURL {
            check(
                backupURL.lastPathComponent.hasPrefix("history-dañado-") && backupURL.lastPathComponent.hasSuffix(".json"),
                "El respaldo de JSON dañado debe llamarse history-dañado-<fecha>.json"
            )
            check(fm.fileExists(atPath: backupURL.path), "El archivo renombrado de JSON dañado debe existir en disco")
        } else {
            check(false, "Con JSON dañado debe devolverse corruptedBackupURL")
        }
    }
}
