import Foundation

public struct InlineAutocompleteMatch: Sendable, Equatable {
    public let displayedText: String
    public let selectedRange: NSRange

    public init(displayedText: String, selectedRange: NSRange) {
        self.displayedText = displayedText
        self.selectedRange = selectedRange
    }
}

public enum InlineAutocomplete {
    public static func match(typed: String, candidateName: String) -> InlineAutocompleteMatch? {
        guard let prefixUTF16Length = matchingNormalizedPrefixUTF16Length(
            typed: typed,
            candidateName: candidateName
        ) else {
            return nil
        }
        return buildMatch(
            typed: typed,
            candidateName: candidateName,
            prefixUTF16Length: prefixUTF16Length
        )
    }

    public static func buildMatch(
        typed: String,
        candidateName: String,
        prefixUTF16Length: Int
    ) -> InlineAutocompleteMatch? {
        let candidateNSString = candidateName as NSString
        guard !typed.isEmpty,
              prefixUTF16Length > 0,
              prefixUTF16Length < candidateNSString.length else {
            return nil
        }

        let tail = candidateNSString.substring(from: prefixUTF16Length)
        let displayedText = typed + tail
        let typedUTF16Length = (typed as NSString).length
        let tailUTF16Length = (tail as NSString).length
        return InlineAutocompleteMatch(
            displayedText: displayedText,
            selectedRange: NSRange(location: typedUTF16Length, length: tailUTF16Length)
        )
    }

    public static func matchingNormalizedPrefixUTF16Length(
        typed: String,
        candidateName: String
    ) -> Int? {
        let normalizedTyped = TextNormalizer.normalize(typed)
        guard !normalizedTyped.isEmpty else { return nil }
        let normalizedName = TextNormalizer.normalize(candidateName)
        guard normalizedName.hasPrefix(normalizedTyped) else { return nil }

        var accumulated = ""
        var utf16Count = 0
        for character in candidateName {
            let folded = TextNormalizer.normalize(String(character))
            accumulated.append(folded)
            utf16Count += String(character).utf16.count
            if accumulated == normalizedTyped {
                return utf16Count
            }
            if accumulated.count > normalizedTyped.count {
                return nil
            }
        }
        return nil
    }
}
