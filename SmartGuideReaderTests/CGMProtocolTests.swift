//  CGMProtocolTests.swift
//  Bytes reais capturados de um SmartGuide (nRF Connect, out/2026), publicados
//  no projeto cgm-probe. Rode com Cmd+U no Xcode, sem precisar do sensor.

import XCTest
@testable import SmartGuideReader

final class CGMProtocolTests: XCTestCase {

    func bytes(_ s: String) -> [UInt8] {
        let h = s.replacingOccurrences(of: " ", with: "")
        return stride(from: 0, to: h.count, by: 2).map {
            let i = h.index(h.startIndex, offsetBy: $0)
            return UInt8(h[i..<h.index(i, offsetBy: 2)], radix: 16)!
        }
    }

    // mySugr mostrava 94 mg/dL, seta estável.
    lazy var measurement = bytes("0D 43 5E 00 6E 28 02 05 E0 59 00 78 53")
    lazy var status = bytes("6C 28 00 02 00 30 BF")
    lazy var sessionStart = bytes("EA 07 0A 0D 08 37 05 00 FF 15 48")
    lazy var runTime = bytes("50 01 C6 32")

    func testCRCMatchesCapturedRecords() {
        for r in [measurement, status, sessionStart, runTime] {
            XCTAssertTrue(hasValidTrailingCRC(r), hex(r))
        }
    }

    func testCRCMatchesJugglucoCommands() {
        XCTAssertEqual(withCRC([0x02]), bytes("02 95 2C"))
        XCTAssertEqual(withCRC([0x05, 0x00, 0x00]), bytes("05 00 00 8E 00"))
        XCTAssertTrue(hasValidTrailingCRC(bytes("03 05 7D 8D")))
    }

    func testCRCDetectsCorruption() {
        var bad = measurement; bad[2] = 0x5F
        XCTAssertFalse(hasValidTrailingCRC(bad))
    }

    func testSFLOAT() {
        XCTAssertEqual(decodeSFLOAT(0x005E), 94)
        XCTAssertEqual(decodeSFLOAT(0xE005), 0.05, accuracy: 1e-9)
        XCTAssertEqual(decodeSFLOAT(0x0FFF), -1)
        XCTAssertEqual(decodeSFLOAT(0xF3BB), 95.5, accuracy: 1e-9)
        XCTAssertEqual(decodeSFLOAT(0x0802), -.infinity)
        XCTAssertEqual(decodeSFLOAT(0x07FE), .infinity)
        XCTAssertTrue(decodeSFLOAT(0x07FF).isNaN)
    }

    func testMeasurement() throws {
        let m = try XCTUnwrap(parseMeasurements(measurement).first)
        XCTAssertEqual(m.glucoseMgDl, 94)
        XCTAssertEqual(m.timeOffsetMinutes, 10350)
        XCTAssertEqual(m.trendMgDlPerMin!, 0.05, accuracy: 1e-9)
        XCTAssertEqual(m.qualityPercent, 89)
        XCTAssertEqual(m.annunciation.descriptions, ["Calibração não permitida"])
        XCTAssertFalse(m.annunciation.hasProblem)
        XCTAssertTrue(m.crcValid)
        XCTAssertEqual(TrendArrow(mgDlPerMin: m.trendMgDlPerMin), .flat)
    }

    func testTwoRecordsInOneNotification() throws {
        XCTAssertEqual(try parseMeasurements(measurement + measurement).count, 2)
    }

    func testLowReading() throws {
        let lo = withCRC(bytes("08 00 02 08 10 00"))
        XCTAssertEqual(try parseMeasurements(lo).first?.glucoseMgDl, -.infinity)
    }

    func testRealLOPacketFromSensor() throws {
        // Status 0x08, Cal/Temp 0x02, Warning 0x40 (abaixo da faixa).
        let m = try XCTUnwrap(parseMeasurements(bytes("0F E3 02 08 E5 15 08 02 40 F0 FF 38 00 64 27")).first)
        XCTAssertEqual(m.glucoseMgDl, -.infinity)
        XCTAssertTrue(m.crcValid)
        XCTAssertTrue(m.annunciation.descriptions.contains("Abaixo da faixa do dispositivo"))
        XCTAssertTrue(m.annunciation.descriptions.contains("Calibração não permitida"))
    }

    func testSensorErrorPacketIsNaN() throws {
        // Pacote de erro/aquecimento visto pelo Juggluco.
        let m = try XCTUnwrap(parseMeasurements(bytes("0E C3 FF 07 AF 46 08 02 FF 07 FF 07 EA 5C")).first)
        XCTAssertTrue(m.glucoseMgDl.isNaN)
        XCTAssertFalse(m.isUsable)
    }

    func testTruncatedThrows() {
        XCTAssertThrowsError(try parseMeasurements(Array(measurement[0..<8])))
    }

    func testSessionStartAndReadingTime() throws {
        let s = try parseSessionStartTime(sessionStart)
        XCTAssertEqual(s.utc, ISO8601DateFormatter().date(from: "2026-10-13T08:55:05Z"))
        XCTAssertEqual(s.crcValid, true)
        let m = try XCTUnwrap(parseMeasurements(measurement).first)
        XCTAssertEqual(m.time(from: s.utc), ISO8601DateFormatter().date(from: "2026-10-20T13:25:05Z"))
    }

    func testRunTimeAndStatus() throws {
        XCTAssertEqual(try parseSessionRunTimeHours(runTime), 336)
        let st = try parseStatus(status)
        XCTAssertEqual(st.timeOffsetMinutes, 10348)
        XCTAssertEqual(st.annunciation.descriptions, ["Calibração não permitida"])
    }

    func testFeature() throws {
        let f = try parseFeature(bytes("C1 9B 01 59 00 52"))
        XCTAssertTrue(f.e2eCRCSupported)
        XCTAssertFalse(f.multipleBondSupported)
    }

    func testActivationCommands() throws {
        XCTAssertEqual(CGMCommand.socpStartSession, bytes("1A 5C B0"))
        // Mesmo formato que o app oficial gravou no sensor da captura.
        let d = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-13T08:55:05Z"))
        XCTAssertEqual(CGMCommand.sessionStartTimeWrite(d), sessionStart)
        let r = try XCTUnwrap(SOCPResponse(bytes("1C 1A 01")))
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.requestOpcode, 0x1A)
    }

    func testNeverActivatedSensorStartIsImplausible() throws {
        let s = try parseSessionStartTime(withCRC([0, 0, 0, 0, 0, 0, 0, 0x00, 0xFF]))
        XCTAssertFalse(isPlausibleSessionStart(s.utc))
        XCTAssertTrue(isPlausibleSessionStart(try parseSessionStartTime(sessionStart).utc))
        XCTAssertTrue(SensorAnnunciation(bits: 0x0100).timeSyncRequired)
    }

    func testRACPCommands() {
        XCTAssertEqual(CGMCommand.racpReport(fromOffset: 0x2870), [0x01, 0x03, 0x01, 0x70, 0x28])
        XCTAssertEqual(RACPResponse([0x06, 0x00, 0x01, 0x01]), .success)
        XCTAssertEqual(RACPResponse([0x06, 0x00, 0x01, 0x06]), .noRecords)
    }
}
