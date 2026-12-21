import SwiftUI

/// Une version de CHANGELOG.md (ou CHANGELOG.fr.md) : son numéro, sa date et ses lignes.
struct ChangelogRelease: Identifiable {
    let version: String
    let date: Date?
    let lines: [String]
    var id: String { version }
}

enum Changelog {
    /// Le fichier de la langue de l'interface, copié dans l'app par scripts/build.sh.
    static let releases: [ChangelogRelease] = {
        let name = L10n.isFrench ? "CHANGELOG.fr" : "CHANGELOG"
        guard let url = Bundle.main.url(forResource: name, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }()

    /// « ## 1.6.0 — 2026-12-21 » ouvre une version, « - texte » en est une ligne ; le reste est ignoré.
    static func parse(_ text: String) -> [ChangelogRelease] {
        var releases: [ChangelogRelease] = []
        var current: (version: String, date: Date?, lines: [String])?
        func close() {
            if let c = current { releases.append(ChangelogRelease(version: c.version, date: c.date, lines: c.lines)) }
        }
        // Le jour dans le fuseau de l'utilisateur : lu en UTC, le 21 s'afficherait le 20 en Amérique.
        func day(_ text: String) -> Date? {
            let n = text.trimmingCharacters(in: .whitespaces).split(separator: "-").compactMap { Int($0) }
            guard n.count == 3 else { return nil }
            return Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2]))
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                close()
                let parts = line.dropFirst(3).components(separatedBy: " — ")
                current = (parts[0].trimmingCharacters(in: .whitespaces), parts.count > 1 ? day(parts[1]) : nil, [])
            } else if line.hasPrefix("- "), current != nil {
                current?.lines.append(String(line.dropFirst(2)))
            }
        }
        close()
        return releases
    }
}

/// Section « Nouveautés » de la fenêtre : les versions de Brasseur, la plus récente en haut.
struct WhatsNewView: View {
    /// La même largeur que les réglages.
    private static let maxWidth: CGFloat = 720

    var body: some View {
        if Changelog.releases.isEmpty {
            ContentUnavailableView(tr("Nouveautés"), systemImage: "sparkles",
                                   description: Text(tr("La liste des nouveautés n'est pas dans cette copie de Brasseur.")))
        } else {
            Form {
                ForEach(Changelog.releases) { release in
                    Section {
                        ForEach(Array(release.lines.enumerated()), id: \.offset) { _, line in
                            Text(markdown(line))
                        }
                    } header: {
                        header(release)
                    }
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
        }
    }

    private func header(_ release: ChangelogRelease) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(tr("Version %@", release.version))
            if release.version == AppDelegate.version {
                Text(tr("installée"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let date = release.date {
                Text(date.formatted(.dateTime.day().month(.wide).year().locale(L10n.locale)))
                    .foregroundStyle(.secondary)
                    .fontWeight(.regular)
            }
        }
    }

    /// Le `code` des lignes, comme sur le site.
    private func markdown(_ line: String) -> AttributedString {
        (try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(line)
    }
}
