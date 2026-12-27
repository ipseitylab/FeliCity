import Foundation
import FelCodec

/// The units passed across the localization ABI are cents, metres and absolute dates.
public enum MessageValue: Sendable {
  case integer(Int), decimal(Double), money(Int64), length(Double)
  case date(Date), time(Date), text(String), select(String)

  fileprivate var kind: LanguagePack.Argument {
    switch self {
    case .integer: .integer
    case .decimal: .decimal
    case .money: .money
    case .length: .length
    case .date: .date
    case .time: .time
    case .text: .text
    case .select: .select
    }
  }

  fileprivate var number: Double? {
    switch self {
    case .integer(let n): Double(n)
    case .decimal(let n), .length(let n): n
    case .money(let cents): Double(cents)/100
    case .date(let d), .time(let d): d.timeIntervalSince1970 * 1000
    default: nil
    }
  }

  fileprivate func formatted(_ locale: Locale, imperial: Bool?) -> String {
    switch self {
    case .integer(let n): return n.formatted(.number.locale(locale))
    case .decimal(let n): return n.formatted(.number.locale(locale))
    case .money(let cents):
      let units = Decimal(cents)/100
      return "₣ " + units.formatted(.number.precision(.fractionLength(2)).locale(locale))
    case .date(let d): return d.formatted(.dateTime.year().month().day().locale(locale))
    case .time(let d): return d.formatted(.dateTime.hour().minute().locale(locale))
    case .length(let metres):
      let feet = imperial ?? (locale.measurementSystem == .us)
      let unit: UnitLength = feet ? .feet : .meters
      let value = Measurement(value: metres, unit: UnitLength.meters).converted(to: unit)
      return value.formatted(.measurement(width: .abbreviated, usage: .asProvided,
        numberFormatStyle: .number.precision(.fractionLength(0...2))).locale(locale))
    case .select(let text), .text(let text): return text
    }
  }
}

private let invalid = Violation("Invalid ICU message or argument signature")

/// ICU's C formatter accepts positional variadic arguments. Compile the names
/// and nesting here, and ask ICU to format each typed operand, select a branch
/// and substitute #. Translation text can never change the variadic ABI.
public struct CompiledMessage: Sendable {
  private enum Part: Sendable {
    case literal(String), pound
    case value(String, String?)
    case branch(String, String, [[Part]])
  }
  private let parts: [Part]
  private let signature: [String: LanguagePack.Argument]
  private let locale: String

  static func validLocale(_ locale: String) -> Bool {
    !locale.isEmpty && locale.utf8.count <= 64 && !locale.utf8.contains(0) && fel_valid_locale(locale) != 0
  }

  public init(_ message: LanguagePack.Message, locale: String) throws {
    guard Self.validLocale(locale), message.pattern.utf8.count <= 8192, message.args.count <= 32,
          !message.pattern.utf8.contains(0) else { throw invalid }
    let pattern = message.pattern
    self.locale = locale
    signature = message.args
    if !pattern.contains(where: { "{}'".contains($0) }) && signature.isEmpty {
      parts = [.literal(pattern)]
      return
    }
    var parser = Parser(input: Array(pattern.unicodeScalars), args: message.args)
    parts = try parser.body(depth: 0)
    guard parser.at == parser.input.count, parser.used == Set(message.args.keys) else { throw invalid }
    let utf16 = Array(pattern.utf16)
    guard fel_valid_message(utf16, Int32(utf16.count), locale) != 0 else { throw invalid }
  }

  public func format(_ arguments: [String: MessageValue], imperial: Bool? = nil) throws -> String {
    guard arguments.mapValues(\.kind) == signature else { throw invalid }
    let region = Locale(identifier: locale)
    var result = ""
    func field(_ pattern: String, _ value: MessageValue) throws -> String {
      let utf16 = Array(pattern.utf16)
      var output = Array(repeating: UInt16(0), count: 8192)
      let count: Int32
      if case .select(let key) = value {
        guard key.utf8.count <= 8192, !key.utf8.contains(0) else { throw invalid }
        count = fel_message_select(utf16, Int32(utf16.count), locale, Array(key.utf16) + [0], &output, 8192)
      } else {
        guard let n = value.number, n.isFinite else { throw invalid }
        count = fel_message_number(utf16, Int32(utf16.count), locale, n, &output, 8192)
      }
      guard count >= 0 else { throw invalid }
      return String(decoding: output.prefix(Int(count)), as: UTF16.self)
    }
    func append(_ nodes: [Part], pound: String = "#") throws {
      for part in nodes {
        switch part {
        case .literal(let text): result += text
        case .pound: result += pound
        case let .value(name, pattern):
          guard let value = arguments[name], value.number?.isFinite != false else { throw invalid }
          if let pattern { result += try field(pattern, value) }
          else { result += value.formatted(region, imperial: imperial) }
        case let .branch(name, pattern, variants):
          guard let value = arguments[name] else { throw invalid }
          let selected = try field(pattern, value).split(separator: ":", maxSplits: 1)
          guard let head = selected.first, let id = Int(head), variants.indices.contains(id) else { throw invalid }
          try append(variants[id], pound: selected.count > 1 ? String(selected[1]) : "#")
        }
        guard result.utf8.count <= 65536 else { throw invalid }
      }
    }
    try append(parts)
    return result
  }

  private struct Parser {
    let input: [Unicode.Scalar]
    let args: [String: LanguagePack.Argument]
    var at = 0
    var used = Set<String>()
    var next: Unicode.Scalar? { at < input.count ? input[at] : nil }
    mutating func take(_ c: Unicode.Scalar) -> Bool {
      guard next == c else { return false }
      at += 1
      return true
    }
    mutating func skipSpaces() {
      while next?.properties.isWhitespace == true { at += 1 }
    }
    mutating func token(until end: String) -> String {
      let start = at
      while let c = next, !end.unicodeScalars.contains(c) { at += 1 }
      return String(String.UnicodeScalarView(input[start..<at])).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    mutating func body(depth: Int, plural: Bool = false, choice: Bool = false) throws -> [Part] {
      guard depth <= 24 else { throw invalid }
      var parts = [Part]()
      var text = ""
      func flush() {
        if !text.isEmpty { parts.append(.literal(text)); text = "" }
      }
      while let c = next, c != "}", !(choice && c == "|") {
        at += 1
        if c == "{" {
          flush()
          parts.append(try argument(depth))
        } else if plural && c == "#" {
          flush()
          parts.append(.pound)
        } else if c == "'" {
          if take("'") { text.append("'") }
          else if next == "{" || next == "}" || (plural && next == "#") || (choice && next == "|") {
            while let quoted = next {
              at += 1
              if quoted == "'" && !take("'") { break }
              text.unicodeScalars.append(quoted)
            }
          } else { text.append("'") }
        } else { text.unicodeScalars.append(c) }
      }
      flush()
      return parts
    }
    mutating func argument(_ depth: Int) throws -> Part {
      let name = token(until: ",}")
      guard let arg = args[name], !name.isEmpty, name.first?.isNumber == false else { throw invalid }
      used.insert(name)
      if take("}") { return .value(name, nil) }
      guard take(",") else { throw invalid }
      let type = token(until: ",}").lowercased()
      let numeric = [.integer, .decimal, .money, .length].contains(arg)
      switch type {
      case "select", "plural", "selectordinal", "choice":
        guard (type == "select" ? arg == .select : numeric), take(",") else { throw invalid }
        var options = [[Part]]()
        var pattern = "{0,\(type),"
        let plural = type == "plural" || type == "selectordinal"
        if type == "choice" {
          repeat {
            let threshold = token(until: "#<≤{}|")
            guard let op = next, "#<≤".unicodeScalars.contains(op), isNumber(threshold) else { throw invalid }
            at += 1
            if !options.isEmpty { pattern += "|" }
            pattern += threshold + String(op) + String(options.count)
            options.append(try body(depth: depth+1, choice: true))
          } while take("|")
        } else {
          skipSpaces()
          if plural, input[at...].starts(with: "offset:".unicodeScalars) {
            at += 7
            skipSpaces()
            let offset = token(until: " \t\r\n{}")
            guard isNumber(offset) else { throw invalid }
            pattern += "offset:\(offset) "
          }
          while true {
            skipSpaces()
            if next == "}" { break }
            let label = token(until: "{}")
            guard !label.isEmpty, !label.contains("'"), take("{") else { throw invalid }
            pattern += label + " {" + String(options.count) + (plural ? ":#} " : "} ")
            options.append(try body(depth: depth+1, plural: plural))
            guard take("}") else { throw invalid }
          }
        }
        guard take("}"), !options.isEmpty else { throw invalid }
        return .branch(name, pattern + "}", options)
      case "date", "time":
        guard arg == .date || arg == .time else { throw invalid }
      case "number", "spellout", "ordinal", "duration":
        guard numeric else { throw invalid }
      default: throw invalid
      }
      var style = take(",") ? token(until: "{}") : ""
      guard take("}") else { throw invalid }
      // In the C ABI number,integer takes Int32. Use the equivalent number
      // skeleton so all numeric templates accept Double, including large counts.
      if type == "number", style.lowercased() == "integer" { style = ":: precision-integer" }
      return .value(name, "{0," + type + (style.isEmpty ? "" : "," + style) + "}")
    }
    private func isNumber(_ text: String) -> Bool {
      text == "∞" || text == "-∞" || Double(text)?.isFinite == true
    }
  }
}

extension Catalog {
  public func format(_ key: String, _ arguments: [String: MessageValue] = [:], imperial: Bool? = nil) throws -> String {
    guard let entry = resolve(key) else { throw Violation("Missing translation: \(key)") }
    return try CompiledMessage(entry.message, locale: entry.locale).format(arguments, imperial: imperial)
  }
}
