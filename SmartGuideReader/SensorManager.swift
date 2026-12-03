//  SensorManager.swift
//  Conexão BLE com o Accu-Chek SmartGuide via CoreBluetooth.
//
//  Sequência (espelha o que o Juggluco e o mySugr fazem; o app nunca escreve
//  calibração nem altera configurações do sensor):
//    1. conectar -> descobrir serviço 0x181F
//    2. ativar notify em CGM Measurement (2AA7)
//       -> característica criptografada: o iOS mostra o diálogo de pareamento;
//          digite o PIN impresso na tampa do aplicador
//    3. ativar indicate no RACP (2A52) e no SOCP (2AAC)
//    4. ler Feature, Status, Session Start Time e Session Run Time
//    5. SOCP "Get Communication Interval" (só leitura)
//    6. RACP: pedir as leituras que faltam (o sensor guarda ~8 h)
//    7. a partir daí, uma notificação a cada 5 min
//
//  Atenção: o sensor aceita UM pareamento por vez. Parear aqui desvincula o
//  sensor de qualquer outro celular/app.

import Foundation
import CoreBluetooth

@MainActor
final class SensorManager: NSObject, ObservableObject {

    enum State: Equatable {
        case starting, bluetoothOff, unauthorized, scanning, connecting
        case pairing          // aguardando PIN / criptografia
        case connected        // recebendo leituras
        case waiting          // conexão pendente (sensor fora de alcance)
    }

    @Published private(set) var state: State = .starting
    @Published private(set) var sensorName: String?
    @Published private(set) var sessionStart: Date?
    @Published private(set) var sessionHours: Int?
    @Published private(set) var lastStatus: SensorAnnunciation?
    @Published private(set) var log: [String] = []
    /// Sensor nunca ativado (sessão sem hora / "sincronização de hora necessária").
    @Published private(set) var needsActivation = false
    @Published private(set) var activating = false

    let store: GlucoseStore
    let alerts: Alerts

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var chars: [CBUUID: CBCharacteristic] = [:]
    private var pending: [CGMMeasurement] = []      // chegaram antes do Session Start Time
    private var backfillRunning = false

    private let savedIdKey = "sensorPeripheralID"
    private let savedNameKey = "sensorName"
    private let restoreId = "SmartGuideReaderCentral"

    init(store: GlucoseStore, alerts: Alerts) {
        self.store = store
        self.alerts = alerts
        super.init()
        sensorName = UserDefaults.standard.string(forKey: savedNameKey)
        // Restauração de estado: o iOS relança o app em segundo plano quando chega
        // um evento BLE, mesmo que ele tenha sido encerrado pelo sistema.
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: restoreId])
    }

    // MARK: Ações da interface

    /// Procura um sensor novo (anuncia como "AC-<série>").
    func pairNewSensor() {
        forget()
        guard central.state == .poweredOn else { return }
        state = .scanning
        note("Procurando sensor (nome AC-…)")
        // Sem filtro de serviço: o SmartGuide pode não anunciar 0x181F no advertising.
        // Isto só funciona com o app em primeiro plano, o que é ok para o 1º pareamento.
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func forget() {
        central.stopScan()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        chars = [:]
        sessionStart = nil
        UserDefaults.standard.removeObject(forKey: savedIdKey)
        UserDefaults.standard.removeObject(forKey: savedNameKey)
        sensorName = nil
        note("Sensor esquecido. Se o pareamento der erro, apague também o \"AC-…\" em Ajustes > Bluetooth.")
    }

    /// Ativa um sensor novo sem o app oficial, seguindo o padrão Bluetooth CGMS:
    ///   1. SOCP Start Session (0x1A)
    ///   2. grava a hora atual em Session Start Time (0x2AAA)
    ///   3. relê status e hora de início
    /// Não envia calibração.
    func activateSensor() {
        guard let p = peripheral, let socp = chars[CGMUUID.socp], chars[CGMUUID.sessionStartTime] != nil else {
            note("Ativação: sensor não conectado"); return
        }
        activating = true
        note("Ativação 1/2: Start Session → \(hex(CGMCommand.socpStartSession))")
        p.writeValue(Data(CGMCommand.socpStartSession), for: socp, type: .withResponse)
    }

    private func writeSessionStartTime(_ p: CBPeripheral) {
        guard let c = chars[CGMUUID.sessionStartTime] else { activating = false; return }
        let v = CGMCommand.sessionStartTimeWrite(Date())
        note("Ativação 2/2: hora atual → \(hex(v))")
        p.writeValue(Data(v), for: c, type: .withResponse)
    }

    /// Baixa de novo todo o histórico guardado no sensor (~8 h).
    func downloadHistory() {
        requestBackfill(all: true)
    }

    // MARK: Conexão

    private func connectSaved() {
        guard central.state == .poweredOn else { return }
        if let p = peripheral {
            connect(p); return
        }
        guard let s = UserDefaults.standard.string(forKey: savedIdKey),
              let id = UUID(uuidString: s),
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else {
            state = .waiting
            note("Nenhum sensor salvo. Toque em \"Parear sensor\".")
            return
        }
        connect(p)
    }

    private func connect(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        state = .connecting
        // connect() sem timeout: o iOS mantém o pedido pendente indefinidamente e
        // conecta quando o sensor voltar ao alcance (inclusive em segundo plano).
        central.connect(p, options: nil)
    }

    private func requestBackfill(all: Bool = false) {
        guard let p = peripheral, let racp = chars[CGMUUID.racp], !backfillRunning else { return }
        let cmd: [UInt8]
        if !all, let start = sessionStart, let last = store.lastOffset(for: start) {
            cmd = CGMCommand.racpReport(fromOffset: last &+ 1)
        } else {
            cmd = CGMCommand.racpReportAll
        }
        backfillRunning = true
        note("RACP → \(hex(cmd))")
        p.writeValue(Data(cmd), for: racp, type: .withResponse)
    }

    // MARK: Processamento

    private func handleMeasurement(_ value: [UInt8]) {
        do {
            let records = try parseMeasurements(value)
            for m in records {
                if m.crcPresent && !m.crcValid {
                    note("Leitura descartada: CRC inválido \(hex(m.raw))")
                    continue
                }
                if m.glucoseMgDl.isNaN {
                    note("Sem valor (aquecimento/erro do sensor): \(m.annunciation.descriptions.joined(separator: ", "))")
                    continue
                }
                guard let start = sessionStart else { pending.append(m); continue }
                ingest(m, start: start)
            }
        } catch {
            note("Pacote não reconhecido (\(error)): \(hex(value))")
        }
    }

    private func ingest(_ m: CGMMeasurement, start: Date) {
        let isNew = store.add(m, sessionStart: start)
        guard isNew, let r = store.latest, r.timeOffsetMinutes == m.timeOffsetMinutes else { return }
        // Só alarma leituras recentes (não o histórico que chega pelo RACP).
        if Date().timeIntervalSince(r.date) < 10 * 60 {
            alerts.evaluate(r)
        }
    }

    private func note(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.append("\(f.string(from: Date()))  \(s)")
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }
}

// MARK: - CBCentralManagerDelegate

extension SensorManager: CBCentralManagerDelegate {

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
        MainActor.assumeIsolated {
            if let p = restored {
                peripheral = p
                p.delegate = self
                note("Estado restaurado pelo iOS (\(p.name ?? "sensor"))")
            }
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                alerts.requestPermission()
                if let p = peripheral, p.state == .connected {
                    p.discoverServices([CGMUUID.service])
                } else {
                    connectSaved()
                }
            case .poweredOff: state = .bluetoothOff
            case .unauthorized: state = .unauthorized
            default: break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name
        MainActor.assumeIsolated {
            guard CGMUUID.looksLikeSmartGuide(name) else { return }
            note("Encontrado \(name ?? "?") RSSI \(RSSI)")
            central.stopScan()
            sensorName = name
            UserDefaults.standard.set(name, forKey: savedNameKey)
            connect(p)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        MainActor.assumeIsolated {
            note("Conectado")
            UserDefaults.standard.set(p.identifier.uuidString, forKey: savedIdKey)
            state = .pairing
            p.discoverServices([CGMUUID.service])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            note("Falha ao conectar: \(error?.localizedDescription ?? "-")")
            connect(p)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            // Ignora desconexão de um sensor antigo (ex.: logo após "Parear sensor novo").
            guard p.identifier.uuidString == UserDefaults.standard.string(forKey: savedIdKey) else { return }
            note("Desconectado: \(error?.localizedDescription ?? "ok"). Aguardando o sensor…")
            chars = [:]
            backfillRunning = false
            state = .waiting
            connect(p)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension SensorManager: CBPeripheralDelegate {

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let svc = p.services?.first(where: { $0.uuid == CGMUUID.service }) else {
                note("Serviço CGM 0x181F não encontrado: \(error?.localizedDescription ?? "")")
                return
            }
            p.discoverCharacteristics(nil, for: svc)
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] { chars[c.uuid] = c }
            guard let meas = chars[CGMUUID.measurement] else {
                note("Característica 2AA7 ausente"); return
            }
            note("Ativando notificações (o iOS pode pedir o PIN da tampa do aplicador)")
            p.setNotifyValue(true, for: meas)
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                note("Notify \(c.uuid) falhou: \(error.localizedDescription). PIN errado ou pareamento cancelado?")
                return
            }
            switch c.uuid {
            case CGMUUID.measurement:
                if let racp = chars[CGMUUID.racp] { p.setNotifyValue(true, for: racp) }
            case CGMUUID.racp:
                if let socp = chars[CGMUUID.socp] { p.setNotifyValue(true, for: socp) }
                else { readInfo(p) }
            case CGMUUID.socp:
                readInfo(p)
            default: break
            }
        }
    }

    private func readInfo(_ p: CBPeripheral) {
        state = .connected
        for u in [CGMUUID.feature, CGMUUID.status, CGMUUID.sessionRunTime, CGMUUID.sessionStartTime] {
            if let c = chars[u] { p.readValue(for: c) }
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        let bytes = [UInt8](c.value ?? Data())
        MainActor.assumeIsolated {
            if let error { note("Leitura \(c.uuid) falhou: \(error.localizedDescription)"); return }
            switch c.uuid {
            case CGMUUID.measurement:
                handleMeasurement(bytes)

            case CGMUUID.sessionStartTime:
                do {
                    let s = try parseSessionStartTime(bytes)
                    note("Início da sessão: \(hex(bytes)) = \(s.utc) (CRC \(s.crcValid.map { $0 ? "ok" : "inválido" } ?? "-"))")
                    guard isPlausibleSessionStart(s.utc) else {
                        // Sensor nunca ativado: as leituras ficam na fila até a ativação.
                        sessionStart = nil
                        needsActivation = true
                        note("Sensor ainda não ativado. Toque em \"Ativar sensor\".")
                        return
                    }
                    sessionStart = s.utc
                    needsActivation = lastStatus?.timeSyncRequired ?? false
                    let queued = pending; pending = []
                    queued.forEach { ingest($0, start: s.utc) }
                    // 5. comando só-leitura (igual ao Juggluco); 6. histórico
                    if let socp = chars[CGMUUID.socp] {
                        p.writeValue(Data(CGMCommand.socpGetCommunicationInterval), for: socp, type: .withResponse)
                    }
                    requestBackfill()
                } catch { note("Session Start Time inválido: \(hex(bytes))") }

            case CGMUUID.sessionRunTime:
                sessionHours = try? parseSessionRunTimeHours(bytes)

            case CGMUUID.status:
                if let s = try? parseStatus(bytes) {
                    lastStatus = s.annunciation
                    if s.annunciation.timeSyncRequired || s.annunciation.sessionStopped { needsActivation = true }
                    note("Status: \(s.annunciation.descriptions.isEmpty ? "OK" : s.annunciation.descriptions.joined(separator: ", ")) · \(s.timeOffsetMinutes) min de sessão")
                }

            case CGMUUID.feature:
                if let f = try? parseFeature(bytes) {
                    note("Feature: E2E-CRC \(f.e2eCRCSupported ? "sim" : "não"), múltiplos pareamentos \(f.multipleBondSupported ? "sim" : "não")")
                }

            case CGMUUID.racp:
                switch RACPResponse(bytes) {
                case .success?: note("Histórico recebido")
                case .noRecords?: note("Histórico: nada novo")
                case .other(let code)?: note("RACP respondeu código \(code)")
                case nil: note("RACP: \(hex(bytes))")
                }
                backfillRunning = false

            case CGMUUID.socp:
                if let r = SOCPResponse(bytes), r.requestOpcode == 0x1A {
                    note("Start Session: \(r.codeDescription) (\(hex(bytes)))")
                    // Mesmo se o sensor já tinha sessão iniciada, gravamos a hora.
                    if activating { writeSessionStartTime(p) }
                } else {
                    note("SOCP: \(hex(bytes))")   // 03 05 7D 8D = intervalo de 5 min
                }

            default: break
            }
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                note("Escrita \(c.uuid) falhou: \(error.localizedDescription)")
                if c.uuid == CGMUUID.racp { backfillRunning = false }
                if c.uuid == CGMUUID.sessionStartTime || c.uuid == CGMUUID.socp { activating = false }
                return
            }
            if c.uuid == CGMUUID.sessionStartTime {
                note("Hora gravada no sensor. Relendo status…")
                activating = false
                for u in [CGMUUID.status, CGMUUID.sessionRunTime, CGMUUID.sessionStartTime] {
                    if let ch = chars[u] { p.readValue(for: ch) }
                }
            }
        }
    }
}

func hex(_ b: [UInt8]) -> String {
    b.map { String(format: "%02X", $0) }.joined(separator: " ")
}
