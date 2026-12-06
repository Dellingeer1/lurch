import Foundation
import UpdatesCore

@MainActor
func runUpdatesChecks() {
    do {
        let v123 = AppVersion("1.2.3")
        check(v123 == AppVersion(major: 1, minor: 2, patch: 3), "AppVersion debe leer 1.2.3")
        check(v123?.description == "1.2.3", "AppVersion.description debe devolver 1.2.3")

        let prefixed = AppVersion("v1.2.3")
        check(prefixed == v123, "AppVersion debe aceptar prefijo v")
        check(prefixed?.description == "1.2.3", "AppVersion con prefijo v debe describirse sin v")
        check(AppVersion("V1.2.3") == v123, "AppVersion debe aceptar prefijo V")

        let twoPart = AppVersion("1.2")
        check(twoPart == AppVersion(major: 1, minor: 2, patch: 0), "AppVersion debe completar patch con 0 para 1.2")
        check(twoPart?.description == "1.2.0", "AppVersion 1.2 debe describirse como 1.2.0")
        check(AppVersion("v1.2") == AppVersion(major: 1, minor: 2, patch: 0), "AppVersion debe aceptar v1.2")

        let invalidSamples = [
            "",
            "v",
            "1",
            "1.x",
            "1.2.x",
            "1.2.3.4",
            "-1.2.3",
            "1.-2.3",
            "1.2.-3",
            "1.2.",
            ".1.2",
            "1..2",
            "vv1.2.3",
            "1.2.3-beta",
            " 1.2.3 ",
        ]
        for sample in invalidSamples {
            check(AppVersion(sample) == nil, "AppVersion debe rechazar versión inválida \"\(sample)\"")
        }

        let ordered = ["0.9.9", "1.0.0", "1.0.1", "1.1.0", "1.2", "1.2.1", "1.10.0", "2.0.0"].compactMap(AppVersion.init)
        check(ordered.count == 8, "Todas las versiones ordenadas deben ser válidas")
        for index in 0..<(ordered.count - 1) {
            check(
                ordered[index] < ordered[index + 1],
                "AppVersion \(ordered[index]) debe ser menor que \(ordered[index + 1])"
            )
            check(
                !(ordered[index + 1] < ordered[index]),
                "AppVersion \(ordered[index + 1]) no debe ser menor que \(ordered[index])"
            )
        }
        check(AppVersion("1.2") == AppVersion("1.2.0"), "1.2 debe ser igual a 1.2.0")
    }

    do {
        let v = AppVersion(major: 1, minor: 1, patch: 0)
        check(UpdateCheck.assetName(for: v) == "Spotlight-Light-1.1.0.zip", "assetName debe generar Spotlight-Light-1.1.0.zip")
        let v2 = AppVersion("1.2")!
        check(UpdateCheck.assetName(for: v2) == "Spotlight-Light-1.2.0.zip", "assetName debe usar el formato de tres partes")
    }

    do {
        let githubJSON = """
        {
          "url": "https://api.github.com/repos/Dellingeer1/spotlight-light/releases/12345",
          "html_url": "https://github.com/Dellingeer1/spotlight-light/releases/tag/v1.2.0",
          "id": 12345,
          "tag_name": "v1.2.0",
          "target_commitish": "main",
          "name": "Spotlight Light 1.2.0",
          "draft": false,
          "prerelease": false,
          "body": "Mejoras de rendimiento y correcciones.",
          "assets": [
            {
              "id": 999,
              "name": "Spotlight-Light-1.2.0.zip",
              "content_type": "application/zip",
              "size": 2456789,
              "browser_download_url": "https://github.com/Dellingeer1/spotlight-light/releases/download/v1.2.0/Spotlight-Light-1.2.0.zip"
            }
          ]
        }
        """

        let decoded = try? JSONDecoder().decode(ReleaseInfo.self, from: Data(githubJSON.utf8))
        check(decoded != nil, "ReleaseInfo debe decodificar un JSON real de la API de GitHub")
        check(decoded?.tagName == "v1.2.0", "ReleaseInfo.tagName debe coincidir")
        check(decoded?.name == "Spotlight Light 1.2.0", "ReleaseInfo.name debe coincidir")
        check(
            decoded?.htmlURL == URL(string: "https://github.com/Dellingeer1/spotlight-light/releases/tag/v1.2.0"),
            "ReleaseInfo.htmlURL debe coincidir"
        )
        check(decoded?.body == "Mejoras de rendimiento y correcciones.", "ReleaseInfo.body debe coincidir")
        check(decoded?.draft == false, "ReleaseInfo.draft debe ser false")
        check(decoded?.prerelease == false, "ReleaseInfo.prerelease debe ser false")
        check(decoded?.assets.count == 1, "ReleaseInfo debe decodificar los assets")
        check(decoded?.assets.first?.name == "Spotlight-Light-1.2.0.zip", "ReleaseAsset.name debe coincidir")
        check(decoded?.assets.first?.size == 2_456_789, "ReleaseAsset.size debe coincidir")

        let nullableJSON = """
        {
          "tag_name": "v1.2.0",
          "name": null,
          "html_url": null,
          "body": null,
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Spotlight-Light-1.2.0.zip",
              "browser_download_url": "https://github.com/Dellingeer1/spotlight-light/releases/download/v1.2.0/Spotlight-Light-1.2.0.zip",
              "size": null
            }
          ]
        }
        """

        let decodedNullable = try? JSONDecoder().decode(ReleaseInfo.self, from: Data(nullableJSON.utf8))
        check(decodedNullable != nil, "ReleaseInfo debe decodificar campos opcionales en null sin fallar")
        check(decodedNullable?.name == nil, "ReleaseInfo.name en null debe ser nil")
        check(decodedNullable?.htmlURL == nil, "ReleaseInfo.htmlURL en null debe ser nil")
        check(decodedNullable?.body == nil, "ReleaseInfo.body en null debe ser nil")
        check(decodedNullable?.assets.first?.size == nil, "ReleaseAsset.size en null debe ser nil")

        let minimalJSON = """
        {
          "tag_name": "v1.1.0"
        }
        """
        let decodedMinimal = try? JSONDecoder().decode(ReleaseInfo.self, from: Data(minimalJSON.utf8))
        check(decodedMinimal != nil, "ReleaseInfo debe decodificar cuando faltan campos opcionales")
        check(decodedMinimal?.draft == false, "draft ausente debe valer false")
        check(decodedMinimal?.prerelease == false, "prerelease ausente debe valer false")
        check(decodedMinimal?.assets.isEmpty == true, "assets ausente debe ser vacío")
    }

    do {
        let downloadURL = URL(string: "https://github.com/Dellingeer1/spotlight-light/releases/download/v1.2.0/Spotlight-Light-1.2.0.zip")!
        let notesURL = URL(string: "https://github.com/Dellingeer1/spotlight-light/releases/tag/v1.2.0")!
        let validAsset = ReleaseAsset(name: "Spotlight-Light-1.2.0.zip", browserDownloadURL: downloadURL, size: 1024)

        let newerRelease = ReleaseInfo(
            tagName: "v1.2.0",
            name: "Spotlight Light 1.2.0",
            htmlURL: notesURL,
            body: "Notas",
            draft: false,
            prerelease: false,
            assets: [validAsset]
        )
        let newerResult = UpdateCheck.evaluate(currentVersion: "1.1.0", release: newerRelease)
        check(
            newerResult == .available(version: AppVersion(major: 1, minor: 2, patch: 0), downloadURL: downloadURL, notesURL: notesURL),
            "evaluate debe devolver .available cuando hay una versión más nueva con adjunto válido"
        )

        let equalRelease = ReleaseInfo(
            tagName: "v1.1.0",
            htmlURL: notesURL,
            assets: [ReleaseAsset(name: "Spotlight-Light-1.1.0.zip", browserDownloadURL: downloadURL, size: 1024)]
        )
        check(
            UpdateCheck.evaluate(currentVersion: "1.1.0", release: equalRelease) == .upToDate(AppVersion(major: 1, minor: 1, patch: 0)),
            "evaluate debe devolver .upToDate cuando la versión es igual"
        )

        let olderRelease = ReleaseInfo(
            tagName: "v1.0.0",
            htmlURL: notesURL,
            assets: [ReleaseAsset(name: "Spotlight-Light-1.0.0.zip", browserDownloadURL: downloadURL, size: 1024)]
        )
        check(
            UpdateCheck.evaluate(currentVersion: "1.1.0", release: olderRelease) == .upToDate(AppVersion(major: 1, minor: 1, patch: 0)),
            "evaluate debe devolver .upToDate cuando la versión de GitHub es más vieja"
        )

        let draftRelease = ReleaseInfo(tagName: "v1.2.0", draft: true, prerelease: false, assets: [validAsset])
        if case .invalid(let reason) = UpdateCheck.evaluate(currentVersion: "1.1.0", release: draftRelease) {
            check(!reason.isEmpty, "evaluate con borrador debe explicar el motivo")
        } else {
            check(false, "evaluate debe devolver .invalid para un borrador")
        }

        let prerelease = ReleaseInfo(tagName: "v1.2.0", draft: false, prerelease: true, assets: [validAsset])
        if case .invalid(let reason) = UpdateCheck.evaluate(currentVersion: "1.1.0", release: prerelease) {
            check(!reason.isEmpty, "evaluate con prerelease debe explicar el motivo")
        } else {
            check(false, "evaluate debe devolver .invalid para una versión previa")
        }

        let noAssetsRelease = ReleaseInfo(tagName: "v1.2.0", assets: [])
        if case .invalid(let reason) = UpdateCheck.evaluate(currentVersion: "1.1.0", release: noAssetsRelease) {
            check(!reason.isEmpty, "evaluate sin adjunto debe explicar el motivo")
        } else {
            check(false, "evaluate debe devolver .invalid cuando no hay adjunto")
        }

        let wrongAssetRelease = ReleaseInfo(
            tagName: "v1.2.0",
            assets: [ReleaseAsset(name: "Spotlight-Light-1.2.0-arm64.zip", browserDownloadURL: downloadURL, size: 1024)]
        )
        if case .invalid(let reason) = UpdateCheck.evaluate(currentVersion: "1.1.0", release: wrongAssetRelease) {
            check(!reason.isEmpty, "evaluate con adjunto de otro nombre debe explicar el motivo")
        } else {
            check(false, "evaluate debe devolver .invalid cuando el adjunto tiene otro nombre")
        }

        if case .invalid(let reason) = UpdateCheck.evaluate(currentVersion: "desconocida", release: newerRelease) {
            check(!reason.isEmpty, "evaluate con versión actual ilegible debe explicar el motivo")
        } else {
            check(false, "evaluate debe devolver .invalid cuando la versión actual es ilegible")
        }

        let badTagRelease = ReleaseInfo(tagName: "release-uno", assets: [validAsset])
        if case .invalid(let reason) = UpdateCheck.evaluate(currentVersion: "1.1.0", release: badTagRelease) {
            check(!reason.isEmpty, "evaluate con etiqueta ilegible debe explicar el motivo")
        } else {
            check(false, "evaluate debe devolver .invalid cuando la etiqueta es ilegible")
        }
    }

    do {
        let now = Date(timeIntervalSince1970: 1_796_569_200)
        check(UpdateCheck.shouldAutoCheck(lastSuccessfulCheck: nil, now: now), "shouldAutoCheck debe ser true si nunca se revisó")
        check(
            !UpdateCheck.shouldAutoCheck(lastSuccessfulCheck: now.addingTimeInterval(-19 * 3600), now: now),
            "shouldAutoCheck debe ser false a las 19 h"
        )
        check(
            UpdateCheck.shouldAutoCheck(lastSuccessfulCheck: now.addingTimeInterval(-20 * 3600), now: now),
            "shouldAutoCheck debe ser true a las 20 h"
        )
        check(
            UpdateCheck.shouldAutoCheck(lastSuccessfulCheck: now.addingTimeInterval(-25 * 3600), now: now),
            "shouldAutoCheck debe ser true a las 25 h"
        )
        check(
            UpdateCheck.shouldAutoCheck(lastSuccessfulCheck: now.addingTimeInterval(3600), now: now),
            "shouldAutoCheck debe ser true si la fecha guardada es futura"
        )
    }
}
