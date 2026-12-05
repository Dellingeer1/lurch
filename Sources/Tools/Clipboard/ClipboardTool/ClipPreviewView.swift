import AppKit
import ClipboardCore
import UniformTypeIdentifiers

/// Vista previa derecha del panel del historial: texto, imagen o archivos, más pie fijo al fondo (sección 7.1).
@MainActor
final class ClipPreviewView: NSView {
    private let contentContainer = NSView()

    // Vista previa de texto (no editable ni seleccionable, con ajuste de línea y scroll)
    private let textScrollView = NSScrollView()
    private let textView = NSTextView()

    // Vista previa de imagen (centrada, sin deformar y nunca más grande que su tamaño real)
    private let imageView = NSImageView()

    // Vista previa de archivos (ícono de 64 pt + lista desplazable de rutas con ~)
    private let filesContainer = NSView()
    private let fileIconView = NSImageView()
    private let filesScrollView = NSScrollView()
    private let filesTextView = NSTextView()

    // Pie fijo sobre separador horizontal
    private let footerSeparator = NSView()
    private let footerLabel = NSTextField(labelWithString: "")

    private let homeDirectory = NSHomeDirectory()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    /// Muestra la vista previa y el pie del elemento seleccionado.
    func display(
        entry: ClipEntry?,
        store: ClipStore,
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) {
        guard let entry else {
            clear()
            return
        }

        // Liberar siempre la imagen previa antes de cambiar de entrada.
        imageView.image = nil

        switch entry.kind {
        case .text(let text):
            textScrollView.isHidden = false
            imageView.isHidden = true
            filesContainer.isHidden = true

            textView.string = ClipFormatter.previewText(for: text)
            textScrollView.contentView.scroll(to: .zero)
            textScrollView.reflectScrolledClipView(textScrollView.contentView)

        case .image(let info):
            textScrollView.isHidden = true
            imageView.isHidden = false
            filesContainer.isHidden = true

            if let data = try? store.loadImageData(fileName: info.fileName),
               let image = NSImage(data: data) {
                imageView.image = image
            } else {
                imageView.image = nil
            }

        case .files(let paths):
            textScrollView.isHidden = true
            imageView.isHidden = true
            filesContainer.isHidden = false

            if let firstPath = paths.first, FileManager.default.fileExists(atPath: firstPath) {
                fileIconView.image = NSWorkspace.shared.icon(forFile: firstPath)
            } else {
                fileIconView.image = NSWorkspace.shared.icon(for: .item)
            }

            let lines = paths.map { path -> String in
                let displayPath = ClipFormatter.abbreviatePath(path, homeDirectory: homeDirectory)
                if FileManager.default.fileExists(atPath: path) {
                    return displayPath
                }
                return "\(displayPath) (ya no existe)"
            }
            filesTextView.string = lines.joined(separator: "\n")
            filesScrollView.contentView.scroll(to: .zero)
            filesScrollView.reflectScrolledClipView(filesScrollView.contentView)
        }

        footerSeparator.isHidden = false
        footerLabel.isHidden = false
        footerLabel.stringValue = ClipFormatter.previewFooter(
            for: entry,
            now: now,
            calendar: calendar,
            timeZone: timeZone
        )
    }

    /// Libera la imagen y el texto de la vista previa al ocultar el panel (secciones 7.2 y 9).
    func clear() {
        imageView.image = nil
        fileIconView.image = nil
        textView.string = ""
        filesTextView.string = ""
        footerLabel.stringValue = ""
        textScrollView.isHidden = true
        imageView.isHidden = true
        filesContainer.isHidden = true
        footerSeparator.isHidden = true
        footerLabel.isHidden = true
    }

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = CGColor.clear

        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        configureTextPreview()
        configureImagePreview()
        configureFilesPreview()

        footerSeparator.translatesAutoresizingMaskIntoConstraints = false
        footerSeparator.wantsLayer = true
        footerSeparator.layer?.backgroundColor = ClipboardTheme.separatorColor.cgColor

        footerLabel.translatesAutoresizingMaskIntoConstraints = false
        footerLabel.font = ClipboardTheme.previewFooterFont
        footerLabel.textColor = ClipboardTheme.previewFooterColor
        footerLabel.lineBreakMode = .byTruncatingTail
        footerLabel.maximumNumberOfLines = 1
        footerLabel.usesSingleLineMode = true
        footerLabel.cell?.truncatesLastVisibleLine = true

        contentContainer.addSubview(textScrollView)
        contentContainer.addSubview(imageView)
        contentContainer.addSubview(filesContainer)

        addSubview(contentContainer)
        addSubview(footerSeparator)
        addSubview(footerLabel)

        let margin = ClipboardTheme.previewMargin

        NSLayoutConstraint.activate([
            footerLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            footerLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            footerLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            footerSeparator.leadingAnchor.constraint(equalTo: leadingAnchor),
            footerSeparator.trailingAnchor.constraint(equalTo: trailingAnchor),
            footerSeparator.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -ClipboardTheme.previewFooterHeight),
            footerSeparator.heightAnchor.constraint(equalToConstant: ClipboardTheme.separatorHeight),

            contentContainer.topAnchor.constraint(equalTo: topAnchor, constant: margin),
            contentContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            contentContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            contentContainer.bottomAnchor.constraint(equalTo: footerSeparator.topAnchor, constant: -margin),

            textScrollView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            textScrollView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            textScrollView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            textScrollView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),

            imageView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),

            filesContainer.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            filesContainer.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            filesContainer.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            filesContainer.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])

        clear()
    }

    private func configureTextPreview() {
        configureReadOnlyTextView(textView, font: ClipboardTheme.previewTextFont)
        configureScrollView(textScrollView, documentView: textView)
    }

    private func configureImagePreview() {
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyDown
        imageView.imageAlignment = .alignCenter
        imageView.isEditable = false
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    }

    private func configureFilesPreview() {
        filesContainer.translatesAutoresizingMaskIntoConstraints = false

        fileIconView.translatesAutoresizingMaskIntoConstraints = false
        fileIconView.imageScaling = .scaleProportionallyUpOrDown

        configureReadOnlyTextView(filesTextView, font: ClipboardTheme.previewFilePathFont)
        configureScrollView(filesScrollView, documentView: filesTextView)

        filesContainer.addSubview(fileIconView)
        filesContainer.addSubview(filesScrollView)

        NSLayoutConstraint.activate([
            fileIconView.topAnchor.constraint(equalTo: filesContainer.topAnchor, constant: 4),
            fileIconView.centerXAnchor.constraint(equalTo: filesContainer.centerXAnchor),
            fileIconView.widthAnchor.constraint(equalToConstant: ClipboardTheme.previewFileIconSize),
            fileIconView.heightAnchor.constraint(equalToConstant: ClipboardTheme.previewFileIconSize),

            filesScrollView.topAnchor.constraint(equalTo: fileIconView.bottomAnchor, constant: 16),
            filesScrollView.leadingAnchor.constraint(equalTo: filesContainer.leadingAnchor),
            filesScrollView.trailingAnchor.constraint(equalTo: filesContainer.trailingAnchor),
            filesScrollView.bottomAnchor.constraint(equalTo: filesContainer.bottomAnchor),
        ])
    }

    private func configureReadOnlyTextView(_ target: NSTextView, font: NSFont) {
        target.isEditable = false
        target.isSelectable = false
        target.drawsBackground = false
        target.font = font
        target.textColor = ClipboardTheme.previewTextColor
        target.textContainerInset = .zero
        target.textContainer?.lineFragmentPadding = 0
        target.textContainer?.widthTracksTextView = true
        target.isHorizontallyResizable = false
        target.isVerticallyResizable = true
        target.autoresizingMask = [.width]
        target.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    private func configureScrollView(_ scrollView: NSScrollView, documentView: NSView) {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
    }
}
