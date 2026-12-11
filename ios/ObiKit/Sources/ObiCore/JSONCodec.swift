// 使用字节遍历保留有序对象和数字原文，字符串转义交由 Foundation。
import Foundation

private let jsonDepthLimit = 256

private func isJSONNumber(_ value: String) -> Bool {
    value.wholeMatch(of: /-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/) != nil
}

struct JSONParser {
    private let bytes: [UInt8]
    private var offset = 0
    private let stringDecoder = JSONDecoder()

    init(_ data: Data) {
        bytes = Array(data)
    }

    mutating func parse() throws -> JSONValue {
        let value = try readValue(depth: 0)
        skipWhitespace()
        guard offset == bytes.count else { throw invalid() }
        return value
    }

    private mutating func readValue(depth: Int) throws -> JSONValue {
        guard depth <= jsonDepthLimit else { throw JSONValueError.nestingLimit }
        skipWhitespace()
        guard let byte = current else { throw invalid() }
        switch byte {
        case 0x6E: try readLiteral("null"); return .null
        case 0x74: try readLiteral("true"); return .bool(true)
        case 0x66: try readLiteral("false"); return .bool(false)
        case 0x22: return .string(try readString())
        case 0x5B: return .array(try readArray(depth: depth))
        case 0x7B: return .object(try readObject(depth: depth))
        case 0x2D, 0x30...0x39: return .number(try readNumber())
        default: throw invalid()
        }
    }

    private mutating func readArray(depth: Int) throws -> [JSONValue] {
        offset += 1
        skipWhitespace()
        if consume(0x5D) { return [] }
        var items: [JSONValue] = []
        repeat {
            items.append(try readValue(depth: depth + 1))
            skipWhitespace()
        } while consume(0x2C)
        guard consume(0x5D) else { throw invalid() }
        return items
    }

    private mutating func readObject(depth: Int) throws -> [JSONMember] {
        offset += 1
        skipWhitespace()
        if consume(0x7D) { return [] }
        var members: [JSONMember] = []
        repeat {
            skipWhitespace()
            let key = try readString()
            skipWhitespace()
            guard consume(0x3A) else { throw invalid() }
            let value = try readValue(depth: depth + 1)
            members.append(JSONMember(key, value))
            skipWhitespace()
        } while consume(0x2C)
        guard consume(0x7D) else { throw invalid() }
        return members
    }

    private mutating func readString() throws -> String {
        let start = offset
        guard consume(0x22) else { throw invalid() }
        var escaped = false
        while let byte = current {
            switch byte {
            case 0x22:
                let content = bytes[(start + 1)..<offset]
                offset += 1
                if escaped, let value = try? stringDecoder.decode(String.self, from: Data(bytes[start..<offset])) {
                    return value
                }
                if !escaped, let value = String(bytes: content, encoding: .utf8) {
                    return value
                }
                throw JSONValueError.invalidJSON(offset: start)
            case 0x5C:
                escaped = true
                offset += 1
                guard current != nil else { throw invalid() }
            case 0x00...0x1F:
                throw invalid()
            default:
                break
            }
            offset += 1
        }
        throw invalid()
    }

    private mutating func readNumber() throws -> String {
        let start = offset
        number: while let byte = current {
            switch byte {
            case 0x30...0x39, 0x2D, 0x2B, 0x2E, 0x65, 0x45: offset += 1
            default: break number
            }
        }
        let value = String(decoding: bytes[start..<offset], as: UTF8.self)
        guard isJSONNumber(value) else { throw JSONValueError.invalidJSON(offset: start) }
        return value
    }

    private mutating func readLiteral(_ literal: String) throws {
        for byte in literal.utf8 {
            guard consume(byte) else { throw invalid() }
        }
    }

    private mutating func skipWhitespace() {
        while let byte = current, byte == 0x20 || (0x09...0x0A).contains(byte) || byte == 0x0D {
            offset += 1
        }
    }

    private var current: UInt8? {
        offset < bytes.count ? bytes[offset] : nil
    }

    private mutating func consume(_ byte: UInt8) -> Bool {
        guard current == byte else { return false }
        offset += 1
        return true
    }

    private func invalid() -> JSONValueError {
        .invalidJSON(offset: offset)
    }
}

struct JSONWriter {
    private(set) var data = Data()
    private let stringEncoder = JSONEncoder()

    mutating func write(_ value: JSONValue, depth: Int = 0) throws {
        guard depth <= jsonDepthLimit else { throw JSONValueError.nestingLimit }
        switch value {
        case .null: append("null")
        case .bool(let value): append(value ? "true" : "false")
        case .number(let text):
            guard isJSONNumber(text) else { throw JSONValueError.invalidNumber(text) }
            append(text)
        case .string(let text):
            data.append(try stringEncoder.encode(text))
        case .array(let values):
            data.append(0x5B)
            for (index, value) in values.enumerated() {
                if index > 0 { data.append(0x2C) }
                try write(value, depth: depth + 1)
            }
            data.append(0x5D)
        case .object(let members):
            data.append(0x7B)
            for (index, member) in members.enumerated() {
                if index > 0 { data.append(0x2C) }
                data.append(try stringEncoder.encode(member.key))
                data.append(0x3A)
                try write(member.value, depth: depth + 1)
            }
            data.append(0x7D)
        }
    }

    private mutating func append(_ text: String) {
        data.append(contentsOf: text.utf8)
    }
}
