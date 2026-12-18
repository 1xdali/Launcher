import AppKit

protocol SearchBarViewDelegate: AnyObject {
    func searchBar(_ searchBar: SearchBarView, didChangeText text: String)
    func searchBarDidSubmit(_ searchBar: SearchBarView)
    func searchBarDidEscape(_ searchBar: SearchBarView)
    func searchBar(_ searchBar: SearchBarView, didPressArrowKey keyCode: UInt16)
}

final class SearchBarView: NSView, NSTextFieldDelegate {
    weak var delegate: SearchBarViewDelegate?
    private let glassLayer = NSView()
    private let iconView = NSImageView()
    let textField = NSTextField()
    private let clearButton = NSButton()

    var text: String {
        get { textField.currentEditor()?.string ?? textField.stringValue }
        set {
            if let ed = textField.currentEditor(), ed.string != newValue {
                ed.inputContext?.discardMarkedText(); ed.string = newValue
                ed.selectedRange = NSRange(location: newValue.utf16.count, length: 0)
            }
            textField.stringValue = newValue; clearButton.isHidden = newValue.isEmpty
        }
    }

    override init(frame: NSRect) { super.init(frame: frame); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }

    private func setup() {
        wantsLayer = true; layer?.cornerRadius = 15; layer?.masksToBounds = true
        layer?.borderWidth = 0.9; layer?.borderColor = NSColor(white: 1, alpha: 0.34).cgColor

        glassLayer.wantsLayer = true; glassLayer.layer?.backgroundColor = NSColor(white: 1, alpha: 0.16).cgColor
        glassLayer.autoresizingMask = [.width, .height]; addSubview(glassLayer)

        iconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12.5, weight: .medium))
        iconView.contentTintColor = NSColor(white: 1, alpha: 0.85)

        textField.isBordered = false; textField.isBezeled = false; textField.drawsBackground = false
        textField.focusRingType = .none; textField.font = .systemFont(ofSize: 13.5)
        textField.textColor = .white; textField.alignment = .left; textField.delegate = self

        clearButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)
        clearButton.isBordered = false; clearButton.contentTintColor = NSColor(white: 1, alpha: 0.72)
        clearButton.target = self; clearButton.action = #selector(clearClicked); clearButton.isHidden = true

        [iconView, textField, clearButton].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; addSubview($0) }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13), iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 14), iconView.heightAnchor.constraint(equalToConstant: 14),
            textField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            textField.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -6), textField.centerYAnchor.constraint(equalTo: centerYAnchor),
            clearButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8), clearButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 16), clearButton.heightAnchor.constraint(equalToConstant: 16)
        ])
        refreshLocalizedText()
    }

    func refreshLocalizedText() {
        let label = L("Search apps", "搜索应用")
        textField.placeholderAttributedString = NSAttributedString(string: label, attributes: [.foregroundColor: NSColor(white: 1, alpha: 0.78), .font: NSFont.systemFont(ofSize: 13.5)])
        textField.setAccessibilityLabel(label); clearButton.setAccessibilityLabel(L("Clear search", "清除搜索内容"))
    }

    override func layout() { super.layout(); glassLayer.frame = bounds; layer?.cornerRadius = bounds.height / 2 }
    func focus() { window?.makeFirstResponder(textField) }
    func beginTyping(with event: NSEvent) { focus(); textField.currentEditor()?.keyDown(with: event) }

    @objc private func clearClicked() { text = ""; delegate?.searchBar(self, didChangeText: ""); focus() }
    func controlTextDidChange(_ obj: Notification) { clearButton.isHidden = text.isEmpty; delegate?.searchBar(self, didChangeText: text) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if textView.hasMarkedText() { return false }
        switch sel {
        case #selector(NSResponder.insertTab(_:)) where !text.isEmpty: delegate?.searchBar(self, didPressArrowKey: 124); return true
        case #selector(NSResponder.insertBacktab(_:)) where !text.isEmpty: delegate?.searchBar(self, didPressArrowKey: 123); return true
        case #selector(NSResponder.insertNewline(_:)): delegate?.searchBarDidSubmit(self); return true
        case #selector(NSResponder.cancelOperation(_:)): delegate?.searchBarDidEscape(self); return true
        case #selector(NSResponder.moveUp(_:)): delegate?.searchBar(self, didPressArrowKey: 126); return true
        case #selector(NSResponder.moveDown(_:)): delegate?.searchBar(self, didPressArrowKey: 125); return true
        default: return false
        }
    }
}
