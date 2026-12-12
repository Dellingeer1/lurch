import AppKit

@MainActor
public final class LiteralFieldEditor: NSTextView {
    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configureLiteralEditing()
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureLiteralEditing()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLiteralEditing()
    }

    public override func shouldChangeText(
        in affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        if let replacementString,
           affectedCharRange.length > 0,
           affectedCharRange != selectedRange() {
            let currentText = string as NSString
            if affectedCharRange.location != NSNotFound,
               NSMaxRange(affectedCharRange) <= currentText.length {
                let existingText = currentText.substring(with: affectedCharRange)
                if existingText != replacementString,
                   (existingText as NSString).length == (replacementString as NSString).length,
                   existingText.caseInsensitiveCompare(replacementString) == .orderedSame {
                    return false
                }
            }
        }
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }

    private func configureLiteralEditing() {
        isFieldEditor = true
        enabledTextCheckingTypes = 0
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        inlinePredictionType = .no
        if #available(macOS 15.0, *) {
            writingToolsBehavior = .none
            mathExpressionCompletionType = .no
        }
    }
}
