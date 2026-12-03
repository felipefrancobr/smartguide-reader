//  CGMProtocol.swift
//  Decodificação do Bluetooth SIG Continuous Glucose Monitoring Service (0x181F),
//  usado pelo sensor Accu-Chek SmartGuide.
//
//  Tudo aqui é lógica pura (sem CoreBluetooth), para poder ser testado com
//  bytes capturados de um sensor real (ver SmartGuideReaderTests).
//  Todos os campos multi-byte são little-endian. O SmartGuide termina cada
//  registro com um E2E-CRC de 2 bytes (CRC-16/MCRF4XX).

import Foundation
import CoreBluetooth

enum CGMUUID {
    static let service          = CBUUID(string: "181F")
    static let measurement      = CBUUID(string: "2AA7") // notify
    static let feature          = CBUUID(string: "2AA8") // read
    static let status           = CBUUID(string: "2AA9") // read
    static let sessionStartTime = CBUUID(string: "2AAA") // read
    static let sessionRunTime   = CBUUID(string: "2AAB") // read
    static let racp             = CBUUID(string: "2A52") // write + indicate
    static let socp             = CBUUID(string: "2AAC") // write + indicate

    /// O SmartGuide anuncia com nome "AC-<número de série>".
    static func looksLikeSmartGuide(_ name: String?) -> Bool {
        name?.hasPrefix("AC-") ?? false
    }
}

// MARK: - Erros

enum CGMParseError: Error, Equatable {
    case badLength(Int)
    case badSize(Int, at: Int)
    case unexpectedTrailingBytes(Int)
}

// MARK: - Primitivas

@inline(__always)
func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
    UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
}

/// CRC-16/MCRF4XX: polinômio CCITT refletido (0x8408), init 0xFFFF, sem XOR final.
func crc16MCRF4XX<C: Collection>(_ data: C) -> UInt16 where C.Element == UInt8 {
    var crc: UInt16 = 0xFFFF
    for byte in data {
        crc ^= UInt16(byte)
        for _ in 0..<8 {
            crc = (crc & 1) != 0 ? (crc >> 1) ^ 0x8408 : crc >> 1
        }
    }
    return crc
}

/// True se os 2 últimos bytes forem um E2E-CRC válido sobre os bytes anteriores.
func hasValidTrailingCRC(_ record: [UInt8]) -> Bool {
    guard record.count >= 3 else { return false }
    let n = record.count
    return crc16MCRF4XX(record[0..<(n - 2)]) == u16(record, n - 2)
}

/// Acrescenta o E2E-CRC (little-endian) ao payload.
func withCRC(_ payload: [UInt8]) -> [UInt8] {
    let crc = crc16MCRF4XX(payload)
    return payload + [UInt8(crc & 0xFF), UInt8(crc >> 8)]
}

/// IEEE-11073 SFLOAT de 16 bits: expoente com sinal de 4 bits (nibble alto),
/// mantissa com sinal de 12 bits. valor = mantissa * 10^expoente.
/// O SmartGuide manda -INFINITY para "LO" (abaixo da faixa) e +INFINITY para "HI".
func decodeSFLOAT(_ raw: UInt16) -> Double {
    switch raw {
    case 0x07FF, 0x0800, 0x0801: return .nan       // NaN, NRes, reservado
    case 0x07FE: return .infinity
    case 0x0802: return -.infinity
    default: break
    }
    var mantissa = Int(raw & 0x0FFF)
    if mantissa >= 0x0800 { mantissa -= 0x1000 }
    var exponent = Int(raw >> 12)
    if exponent >= 0x8 { exponent -= 0x10 }
    return Double(mantissa) * pow(10.0, Double(exponent))
}

// MARK: - Sensor Status Annunciation (24 bits)

struct SensorAnnunciation: Equatable, Codable {
    /// bits 0-7: octeto Status, 8-15: Cal/Temp, 16-23: Warning.
    let bits: UInt32

    static let labels: [Int: String] = [
        0: "Sessão parada",
        1: "Bateria do sensor baixa",
        2: "Tipo de sensor incorreto",
        3: "Falha do sensor",
        4: "Alerta específico do dispositivo",
        5: "Falha geral do dispositivo",
        8: "Sincronização de hora necessária",
        9: "Calibração não permitida",
        10: "Calibração recomendada",
        11: "Calibração necessária",
        12: "Temperatura do sensor alta",
        13: "Temperatura do sensor baixa",
        14: "Calibração pendente",
        16: "Abaixo do nível baixo do paciente",
        17: "Acima do nível alto do paciente",
        18: "Abaixo do nível de hipo",
        19: "Acima do nível de hiper",
        20: "Queda rápida",
        21: "Subida rápida",
        22: "Abaixo da faixa do dispositivo",
        23: "Acima da faixa do dispositivo",
    ]

    var descriptions: [String] {
        (0..<24).compactMap { bit in
            bits & (1 << UInt32(bit)) != 0 ? (Self.labels[bit] ?? "Bit reservado \(bit)") : nil
        }
    }

    var sessionStopped: Bool { bits & 0x01 != 0 }
    /// "Time synchronization between sensor and collector required": o sensor
    /// espera o app gravar a hora atual no Session Start Time (ativação).
    var timeSyncRequired: Bool { bits & (1 << 8) != 0 }
    var sensorMalfunction: Bool { bits & 0x08 != 0 }

    /// Bits que indicam problema de verdade ("Calibração não permitida" é o
    /// estado normal de um SmartGuide em uso e não é tratado como problema).
    /// Máscara: octeto Status inteiro (bits 0-5) + calibração necessária e
    /// temperatura alta/baixa (bits 11-13).
    var hasProblem: Bool { bits & 0x383F != 0 }
}

// MARK: - CGM Measurement (0x2AA7)

struct CGMMeasurement: Equatable {
    /// mg/dL. -infinity = "LO", +infinity = "HI", NaN = sem valor válido
    /// (aquecimento ou erro do sensor).
    let glucoseMgDl: Double
    /// Minutos desde o início da sessão do sensor.
    let timeOffsetMinutes: UInt16
    let trendMgDlPerMin: Double?
    let qualityPercent: Double?
    let annunciation: SensorAnnunciation
    let crcPresent: Bool
    let crcValid: Bool
    let raw: [UInt8]

    var isUsable: Bool {
        (!crcPresent || crcValid) && !glucoseMgDl.isNaN
    }

    func time(from start: Date) -> Date {
        start.addingTimeInterval(TimeInterval(timeOffsetMinutes) * 60)
    }
}

/// Uma notificação pode trazer vários registros seguidos, cada um começando
/// com seu próprio byte de tamanho.
func parseMeasurements(_ value: [UInt8]) throws -> [CGMMeasurement] {
    var records: [CGMMeasurement] = []
    var i = 0
    while i < value.count {
        let size = Int(value[i])
        guard size >= 6, i + size <= value.count else {
            throw CGMParseError.badSize(size, at: i)
        }
        records.append(try parseRecord(Array(value[i..<(i + size)])))
        i += size
    }
    return records
}

private func parseRecord(_ r: [UInt8]) throws -> CGMMeasurement {
    let flags = r[1]
    var p = 6
    // Ordem dos octetos de anúncio no registro: Status, Cal/Temp, Warning.
    // Conferido com o pacote "LO" do SmartGuide (08 02 40): Cal/Temp 0x02 =
    // calibração não permitida (estado normal) e Warning 0x40 = abaixo da faixa.
    var warning: UInt32 = 0, calTemp: UInt32 = 0, status: UInt32 = 0
    func take() throws -> UInt8 {
        guard p < r.count else { throw CGMParseError.badLength(r.count) }
        defer { p += 1 }
        return r[p]
    }
    func takeSFLOAT() throws -> Double {
        guard p + 1 < r.count else { throw CGMParseError.badLength(r.count) }
        defer { p += 2 }
        return decodeSFLOAT(u16(r, p))
    }
    if flags & 0x80 != 0 { status = UInt32(try take()) }
    if flags & 0x40 != 0 { calTemp = UInt32(try take()) }
    if flags & 0x20 != 0 { warning = UInt32(try take()) }
    var trend: Double? = nil
    var quality: Double? = nil
    if flags & 0x01 != 0 { trend = try takeSFLOAT() }
    if flags & 0x02 != 0 { quality = try takeSFLOAT() }

    let remaining = r.count - p
    guard remaining == 0 || remaining == 2 else {
        throw CGMParseError.unexpectedTrailingBytes(remaining)
    }
    return CGMMeasurement(
        glucoseMgDl: decodeSFLOAT(u16(r, 2)),
        timeOffsetMinutes: u16(r, 4),
        trendMgDlPerMin: trend,
        qualityPercent: quality,
        annunciation: SensorAnnunciation(bits: status | calTemp << 8 | warning << 16),
        crcPresent: remaining == 2,
        crcValid: remaining == 2 && hasValidTrailingCRC(r),
        raw: r
    )
}

// MARK: - Session Start Time (0x2AAA)

struct SessionStartTime: Equatable {
    let utc: Date
    let crcValid: Bool?
}

/// Campos de data/hora são hora local do fuso informado; o SmartGuide manda fuso 0 (UTC).
func parseSessionStartTime(_ b: [UInt8]) throws -> SessionStartTime {
    guard b.count == 9 || b.count == 11 else { throw CGMParseError.badLength(b.count) }
    let tz = Int(Int8(bitPattern: b[7]))
    let dst = b[8] == 0xFF ? 0 : Int(b[8])
    var comps = DateComponents()
    comps.timeZone = TimeZone(identifier: "UTC")
    comps.year = Int(u16(b, 0)); comps.month = Int(b[2]); comps.day = Int(b[3])
    comps.hour = Int(b[4]); comps.minute = Int(b[5]); comps.second = Int(b[6])
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    guard let wall = cal.date(from: comps) else { throw CGMParseError.badLength(b.count) }
    return SessionStartTime(
        utc: wall.addingTimeInterval(TimeInterval(-15 * 60 * (tz + dst))),
        crcValid: b.count == 11 ? hasValidTrailingCRC(b) : nil
    )
}

// MARK: - Session Run Time (0x2AAB): vida útil esperada em horas (336 = 14 dias)

func parseSessionRunTimeHours(_ b: [UInt8]) throws -> Int {
    guard b.count == 2 || b.count == 4 else { throw CGMParseError.badLength(b.count) }
    return Int(u16(b, 0))
}

// MARK: - CGM Status (0x2AA9)

struct CGMStatus: Equatable {
    let timeOffsetMinutes: UInt16
    let annunciation: SensorAnnunciation
    let crcValid: Bool?
}

func parseStatus(_ b: [UInt8]) throws -> CGMStatus {
    guard b.count == 5 || b.count == 7 else { throw CGMParseError.badLength(b.count) }
    return CGMStatus(
        timeOffsetMinutes: u16(b, 0),
        annunciation: SensorAnnunciation(bits: UInt32(b[2]) | UInt32(b[3]) << 8 | UInt32(b[4]) << 16),
        crcValid: b.count == 7 ? hasValidTrailingCRC(b) : nil
    )
}

// MARK: - CGM Feature (0x2AA8)

struct CGMFeature: Equatable {
    let bits: UInt32
    var e2eCRCSupported: Bool { bits & (1 << 12) != 0 }
    var multipleBondSupported: Bool { bits & (1 << 13) != 0 }
}

func parseFeature(_ b: [UInt8]) throws -> CGMFeature {
    guard b.count == 6 else { throw CGMParseError.badLength(b.count) }
    return CGMFeature(bits: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16)
}

// MARK: - Comandos

enum CGMCommand {
    /// RACP "Report stored records", todos.
    static let racpReportAll: [UInt8] = [0x01, 0x01]

    /// RACP "Report stored records" com time offset >= `offset` (filtro tipo 0x01).
    static func racpReport(fromOffset offset: UInt16) -> [UInt8] {
        [0x01, 0x03, 0x01, UInt8(offset & 0xFF), UInt8(offset >> 8)]
    }

    /// SOCP "Get CGM Communication Interval" (só leitura, como o Juggluco faz
    /// no primeiro pareamento). Resposta esperada: 03 05 7D 8D (= 5 minutos).
    static let socpGetCommunicationInterval: [UInt8] = withCRC([0x02])

    /// SOCP "Start Session" (0x1A). Inicia a sessão de 14 dias do sensor.
    /// É o que o app oficial faz na ativação. Resposta esperada: 1C 1A 01 + CRC.
    static let socpStartSession: [UInt8] = withCRC([0x1A])

    /// Valor para gravar no Session Start Time (0x2AAA): hora atual em UTC,
    /// fuso 0 e horário de verão "desconhecido" (0xFF), no mesmo formato que o
    /// app oficial grava (ver captura nos testes), + E2E-CRC.
    static func sessionStartTimeWrite(_ date: Date) -> [UInt8] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let y = UInt16(c.year!)
        return withCRC([UInt8(y & 0xFF), UInt8(y >> 8), UInt8(c.month!), UInt8(c.day!),
                        UInt8(c.hour!), UInt8(c.minute!), UInt8(c.second!), 0x00, 0xFF])
    }
}

/// Resposta do SOCP: 1C <opcode pedido> <código> [CRC]. 0x01 = sucesso.
struct SOCPResponse: Equatable {
    let requestOpcode: UInt8
    let code: UInt8
    var success: Bool { code == 0x01 }

    init?(_ v: [UInt8]) {
        guard v.count >= 3, v[0] == 0x1C else { return nil }
        requestOpcode = v[1]; code = v[2]
    }

    var codeDescription: String {
        switch code {
        case 0x01: return "sucesso"
        case 0x02: return "comando não suportado"
        case 0x03: return "parâmetro inválido"
        case 0x04: return "procedimento não concluído"
        case 0x05: return "parâmetro fora da faixa"
        default: return "código \(code)"
        }
    }
}

/// Datas de início antes de 2020 = sessão nunca ativada (o sensor devolve ano 0).
func isPlausibleSessionStart(_ d: Date) -> Bool {
    d > Date(timeIntervalSince1970: 1_577_836_800)   // 2020-01-01
}

/// Resposta do RACP: 06 00 <opcode pedido> <código>. 0x01 = sucesso, 0x06 = sem registros.
enum RACPResponse: Equatable {
    case success
    case noRecords
    case other(UInt8)

    init?(_ v: [UInt8]) {
        guard v.count >= 4, v[0] == 0x06 else { return nil }
        switch v[3] {
        case 0x01: self = .success
        case 0x06: self = .noRecords
        default: self = .other(v[3])
        }
    }
}

// MARK: - Seta de tendência

enum TrendArrow: String {
    case risingFast = "⇈", rising = "↑", risingSlow = "↗", flat = "→",
         fallingSlow = "↘", falling = "↓", fallingFast = "⇊", unknown = "?"

    /// Faixas usuais de CGM, em mg/dL por minuto.
    init(mgDlPerMin rate: Double?) {
        guard let r = rate, r.isFinite else { self = .unknown; return }
        switch r {
        case 3...: self = .risingFast
        case 2..<3: self = .rising
        case 1..<2: self = .risingSlow
        case -1..<1: self = .flat
        case -2 ..< -1: self = .fallingSlow
        case -3 ..< -2: self = .falling
        default: self = .fallingFast
        }
    }
}
