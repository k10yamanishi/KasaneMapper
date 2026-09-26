import Foundation
import Network

/// OSC の引数。
enum OSCArgument: Sendable {
    case int(Int32)
    case float(Float)
    case string(String)
    case bool(Bool)

    var doubleValue: Double? {
        switch self {
        case .int(let v): return Double(v)
        case .float(let v): return Double(v)
        case .bool(let v): return v ? 1 : 0
        case .string(let s): return Double(s)
        }
    }
}

struct OSCMessage: Sendable {
    let address: String
    let arguments: [OSCArgument]
}

/// OSC 1.0 の最小のパーサー (メッセージとバンドル。int32 / float32 / string / T / F だけ)。
enum OSCParser {
    static func parse(_ data: Data) -> [OSCMessage] {
        var messages: [OSCMessage] = []
        parse(data, into: &messages)
        return messages
    }

    private static func parse(_ data: Data, into messages: inout [OSCMessage]) {
        var cursor = Cursor(data: data)
        guard let address = cursor.readString() else { return }
        if address == "#bundle" {
            _ = cursor.readInt64() // timetag
            while let size = cursor.readInt32(), size > 0, let element = cursor.readBytes(Int(size)) {
                parse(element, into: &messages)
            }
            return
        }
        guard address.hasPrefix("/") else { return }
        var arguments: [OSCArgument] = []
        if let tags = cursor.readString(), tags.hasPrefix(",") {
            for tag in tags.dropFirst() {
                switch tag {
                case "i": if let v = cursor.readInt32() { arguments.append(.int(v)) }
                case "f": if let v = cursor.readFloat32() { arguments.append(.float(v)) }
                case "s": if let v = cursor.readString() { arguments.append(.string(v)) }
                case "T": arguments.append(.bool(true))
                case "F": arguments.append(.bool(false))
                case "b": if let size = cursor.readInt32() { _ = cursor.readBytes(Int(size)) }
                default: break
                }
            }
        }
        messages.append(OSCMessage(address: address, arguments: arguments))
    }

    private struct Cursor {
        let data: Data
        var index: Int = 0

        init(data: Data) { self.data = Data(data) }

        mutating func readString() -> String? {
            guard index < data.count else { return nil }
            guard let end = data[index...].firstIndex(of: 0) else { return nil }
            let string = String(decoding: data[index..<end], as: UTF8.self)
            let length = end - index + 1
            index += (length + 3) / 4 * 4
            return string
        }

        mutating func readInt32() -> Int32? {
            guard index + 4 <= data.count else { return nil }
            let value = data[index..<(index + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            index += 4
            return Int32(bitPattern: value)
        }

        mutating func readInt64() -> Int64? {
            guard index + 8 <= data.count else { return nil }
            index += 8
            return 0
        }

        mutating func readFloat32() -> Float? {
            guard let bits = readInt32() else { return nil }
            return Float(bitPattern: UInt32(bitPattern: bits))
        }

        mutating func readBytes(_ count: Int) -> Data? {
            guard count >= 0, index + count <= data.count else { return nil }
            let bytes = data[index..<(index + count)]
            index += (count + 3) / 4 * 4
            return Data(bytes)
        }
    }
}

/// UDP で OSC を受け付ける。受けたメッセージはメインスレッドで `onMessage` に渡す。
@MainActor
final class OSCServer {
    let port: UInt16
    var onMessage: (@MainActor (OSCMessage) -> Void)?
    private var listener: NWListener?

    init(port: UInt16) {
        self.port = port
    }

    func start() throws {
        guard listener == nil, let endpointPort = NWEndpoint.Port(rawValue: port) else { return }
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: endpointPort)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global(qos: .userInitiated))
            self?.receive(on: connection)
        }
        listener.start(queue: .global(qos: .userInitiated))
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private nonisolated func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                let messages = OSCParser.parse(data)
                Task { @MainActor in
                    for message in messages {
                        self.onMessage?(message)
                    }
                }
            }
            if error == nil {
                self.receive(on: connection)
            }
        }
    }
}
