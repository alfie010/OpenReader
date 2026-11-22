import Foundation

enum TextFileLoader {
    nonisolated static func load(from url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard !data.isEmpty else { throw LibraryError.emptyDocument }

        let decoded: String
        if let bomString = decodeUsingBOM(data) {
            decoded = bomString
        } else if let utf8 = String(data: data, encoding: .utf8) {
            decoded = utf8
        } else if let detected = detectAndDecode(data) {
            decoded = detected
        } else if let gb18030 = String(data: data, encoding: Self.gb18030) {
            decoded = gb18030
        } else if let big5 = String(data: data, encoding: Self.big5) {
            decoded = big5
        } else {
            throw TextLoadingError.unsupportedEncoding
        }

        let normalized = normalize(decoded)
        guard !normalized.isEmpty else { throw LibraryError.emptyDocument }
        return normalized
    }

    private nonisolated static func decodeUsingBOM(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if bytes.starts(with: [0xFF, 0xFE, 0x00, 0x00]) {
            return String(data: data.dropFirst(4), encoding: .utf32LittleEndian)
        }
        if bytes.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            return String(data: data.dropFirst(4), encoding: .utf32BigEndian)
        }
        if bytes.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if bytes.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        return nil
    }

    private nonisolated static func detectAndDecode(_ data: Data) -> String? {
        var convertedString: NSString?
        var usedLossyConversion: ObjCBool = false
        let rawEncoding = NSString.stringEncoding(
            for: data,
            encodingOptions: nil,
            convertedString: &convertedString,
            usedLossyConversion: &usedLossyConversion
        )
        guard rawEncoding != 0,
              !usedLossyConversion.boolValue,
              let convertedString
        else {
            return nil
        }
        return convertedString as String
    }

    private nonisolated static func normalize(_ string: String) -> String {
        var result = string.replacingOccurrences(of: "\r\n", with: "\n")
        result = result.replacingOccurrences(of: "\r", with: "\n")
        result = result.replacingOccurrences(of: "\u{FEFF}", with: "")
        result = result.replacingOccurrences(of: "\u{0000}", with: "")
        return result.trimmingCharacters(in: .newlines)
    }

    private nonisolated static var gb18030: String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
    }

    private nonisolated static var big5: String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.big5.rawValue)
            )
        )
    }
}

enum TextLoadingError: LocalizedError {
    case unsupportedEncoding

    var errorDescription: String? {
        switch self {
        case .unsupportedEncoding:
            "无法识别这个文本文件的编码。请将文件另存为 UTF-8 后重试。"
        }
    }
}
