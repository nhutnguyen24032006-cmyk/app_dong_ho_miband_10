import Foundation

struct WearPacket: Equatable {
    let type: WearPacketType
    let subtype: UInt32
    let packetId: UInt32
    let payload: Data

    init(type: WearPacketType, subtype: UInt32, packetId: UInt32 = 0, payload: Data = Data()) {
        self.type = type
        self.subtype = subtype
        self.packetId = packetId
        self.payload = payload
    }

    func encode() -> Data {
        var writer = ProtobufWriter()
        writer.writeUInt32(fieldNumber: 1, value: type.rawValue)
        writer.writeUInt32(fieldNumber: 2, value: subtype)
        if packetId != 0 {
            writer.writeUInt32(fieldNumber: 3, value: packetId)
        }
        if !payload.isEmpty {
            writer.writeBytes(fieldNumber: 4, value: payload)
        }
        return writer.data
    }

    static func decode(from data: Data) throws -> WearPacket {
        var reader = ProtobufReader(data: data)
        let fields = try reader.readFields()
        let rawType = fields.firstField(1)?.uint32Value ?? 0
        let type = WearPacketType(rawValue: rawType) ?? .unknown
        let subtype = fields.firstField(2)?.uint32Value ?? 0
        let packetId = fields.firstField(3)?.uint32Value ?? 0
        let payload = fields.firstField(4)?.dataValue ?? Data()
        return WearPacket(type: type, subtype: subtype, packetId: packetId, payload: payload)
    }

    // MARK: - Auth Builders & Parsers

    static func buildAuthNonceRequest(phoneNonce: Data, phonePublicKey: Data, deviceId: String, packetId: UInt32 = 1) -> WearPacket {
        var w = ProtobufWriter()
        w.writeBytes(fieldNumber: 1, value: phoneNonce)
        w.writeBytes(fieldNumber: 2, value: phonePublicKey)
        w.writeString(fieldNumber: 3, value: deviceId)
        return WearPacket(type: .account, subtype: WearSubtype.authNonceRequest, packetId: packetId, payload: w.data)
    }

    static func buildAuthVerifyRequest(confirmationHMAC: Data, packetId: UInt32 = 2) -> WearPacket {
        var w = ProtobufWriter()
        w.writeBytes(fieldNumber: 1, value: confirmationHMAC)
        return WearPacket(type: .account, subtype: WearSubtype.authVerifyRequest, packetId: packetId, payload: w.data)
    }

    static func parseAuthResponse(_ packet: WearPacket) throws -> (bandNonce: Data, bandPublicKey: Data?) {
        var reader = ProtobufReader(data: packet.payload)
        let fields = try reader.readFields()
        let nonce = fields.firstField(1)?.dataValue ?? Data()
        let pubKey = fields.firstField(2)?.dataValue
        return (nonce, pubKey)
    }

    // MARK: - System Builders & Parsers

    static func buildGetDeviceInfo(packetId: UInt32 = 0) -> WearPacket {
        WearPacket(type: .system, subtype: WearSubtype.getDeviceInfo, packetId: packetId)
    }

    static func buildSyncTime(date: Date = Date(), timeZone: TimeZone = .current, use24Hour: Bool = true, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        let timestamp = UInt32(max(0, Int64(date.timeIntervalSince1970)))
        let tzOffsetMinutes = Int32(timeZone.secondsFromGMT(for: date) / 60)
        w.writeUInt32(fieldNumber: 1, value: timestamp)
        w.writeInt32(fieldNumber: 2, value: tzOffsetMinutes)
        w.writeBool(fieldNumber: 3, value: use24Hour)
        return WearPacket(type: .system, subtype: WearSubtype.syncTime, packetId: packetId, payload: w.data)
    }

    static func buildFindBand(start: Bool, packetId: UInt32 = 0) -> WearPacket {
        WearPacket(
            type: .system,
            subtype: start ? WearSubtype.findBandStart : WearSubtype.findBandStop,
            packetId: packetId
        )
    }

    static func buildDevicePreferences(_ prefs: DevicePreferences, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeBool(fieldNumber: 1, value: prefs.liftToWake)
        w.writeBool(fieldNumber: 2, value: prefs.dndEnabled)
        w.writeInt32(fieldNumber: 3, value: Int32(prefs.dndStartHour))
        w.writeInt32(fieldNumber: 4, value: Int32(prefs.dndEndHour))
        w.writeInt32(fieldNumber: 5, value: Int32(prefs.continuousHRIntervalMinutes))
        w.writeBool(fieldNumber: 6, value: prefs.sleepSpO2Enabled)
        w.writeInt32(fieldNumber: 7, value: Int32(prefs.vibrationStrength))
        w.writeBool(fieldNumber: 8, value: prefs.use24HourClock)
        return WearPacket(type: .system, subtype: WearSubtype.setPreferences, packetId: packetId, payload: w.data)
    }

    static func parseDeviceInfo(_ packet: WearPacket) throws -> BandDeviceInfo {
        var reader = ProtobufReader(data: packet.payload)
        let fields = try reader.readFields()
        return BandDeviceInfo(
            name: fields.firstField(1)?.stringValue ?? "Xiaomi Smart Band 10",
            model: fields.firstField(2)?.stringValue ?? "Xiaomi Smart Band 10",
            firmwareVersion: fields.firstField(3)?.stringValue ?? "—",
            hardwareVersion: fields.firstField(4)?.stringValue ?? "M2457B1",
            macAddress: fields.firstField(5)?.stringValue ?? "—",
            batteryLevel: fields.firstField(6)?.intValue ?? 0,
            isCharging: fields.firstField(7)?.boolValue ?? false,
            lastSyncDate: Date()
        )
    }

    // MARK: - Fitness Builders & Parsers

    static func buildGetTodaySummary(packetId: UInt32 = 0) -> WearPacket {
        WearPacket(type: .fitness, subtype: WearSubtype.getTodaySummary, packetId: packetId)
    }

    static func buildRequestHistorySync(since: Date, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeUInt32(fieldNumber: 1, value: UInt32(max(0, Int64(since.timeIntervalSince1970))))
        return WearPacket(type: .fitness, subtype: WearSubtype.requestHistorySync, packetId: packetId, payload: w.data)
    }

    static func parseFitnessTelemetry(_ packet: WearPacket) throws -> DailyHealthSummary {
        var reader = ProtobufReader(data: packet.payload)
        let fields = try reader.readFields()
        let timestamp = fields.firstField(1)?.uint32Value.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
        return DailyHealthSummary(
            date: timestamp,
            steps: fields.firstField(2)?.intValue ?? 0,
            stepGoal: max(1000, fields.firstField(3)?.intValue ?? 8000),
            caloriesKcal: fields.firstField(4)?.intValue ?? 0,
            distanceMeters: fields.firstField(5)?.intValue ?? 0,
            standingHours: fields.firstField(6)?.intValue ?? 0,
            latestHeartRate: fields.firstField(7)?.intValue,
            restingHeartRate: fields.firstField(8)?.intValue,
            latestSpO2: fields.firstField(9)?.intValue,
            stressLevel: fields.firstField(10)?.intValue
        )
    }

    // MARK: - Watchface Builders & Parsers

    static func buildGetWatchfaceList(packetId: UInt32 = 0) -> WearPacket {
        WearPacket(type: .watchface, subtype: WearSubtype.getWatchfaceList, packetId: packetId)
    }

    static func buildSetWatchface(id: String, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeString(fieldNumber: 1, value: id)
        return WearPacket(type: .watchface, subtype: WearSubtype.setWatchface, packetId: packetId, payload: w.data)
    }

    static func buildDeleteWatchface(id: String, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeString(fieldNumber: 1, value: id)
        return WearPacket(type: .watchface, subtype: WearSubtype.deleteWatchface, packetId: packetId, payload: w.data)
    }

    static func parseWatchfaceList(_ packet: WearPacket) throws -> [BandWatchface] {
        var reader = ProtobufReader(data: packet.payload)
        let fields = try reader.readFields()
        var list: [BandWatchface] = []
        for item in fields.allFields(1) {
            let nested = try item.nestedFields()
            guard let id = nested.firstField(1)?.stringValue else { continue }
            let name = nested.firstField(2)?.stringValue ?? id
            let isActive = nested.firstField(3)?.boolValue ?? false
            let canRemove = nested.firstField(4)?.boolValue ?? true
            let sizeBytes = nested.firstField(5)?.intValue
            let isCustom = nested.firstField(6)?.boolValue ?? canRemove
            let previewHex = nested.firstField(7)?.stringValue
            list.append(BandWatchface(
                id: id,
                name: name,
                isActive: isActive,
                canRemove: canRemove,
                sizeBytes: sizeBytes,
                isCustom: isCustom,
                previewColorHex: previewHex
            ))
        }
        return list
    }

    // MARK: - Mass Transfer (Watchface Upload)

    static func buildMassPrepare(
        fileSize: Int,
        crc32: UInt32,
        type: UInt32 = 1, // 1 = watchface
        filename: String,
        packetId: UInt32 = 0
    ) -> WearPacket {
        var w = ProtobufWriter()
        w.writeUInt32(fieldNumber: 1, value: type)
        w.writeUInt32(fieldNumber: 2, value: UInt32(fileSize))
        w.writeFixed32(fieldNumber: 3, value: crc32)
        w.writeString(fieldNumber: 4, value: filename)
        return WearPacket(type: .mass, subtype: WearSubtype.massPrepare, packetId: packetId, payload: w.data)
    }

    static func buildMassChunk(offset: Int, sequence: UInt32, data: Data, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeUInt32(fieldNumber: 1, value: sequence)
        w.writeUInt32(fieldNumber: 2, value: UInt32(offset))
        w.writeBytes(fieldNumber: 3, value: data)
        return WearPacket(type: .mass, subtype: WearSubtype.massChunk, packetId: packetId, payload: w.data)
    }

    static func buildMassFinish(crc32: UInt32, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeFixed32(fieldNumber: 1, value: crc32)
        return WearPacket(type: .mass, subtype: WearSubtype.massFinish, packetId: packetId, payload: w.data)
    }

    static func parseMassAck(_ packet: WearPacket) throws -> (accepted: Bool, resumeOffset: Int, statusCode: UInt32) {
        var reader = ProtobufReader(data: packet.payload)
        let fields = try reader.readFields()
        let status = fields.firstField(1)?.uint32Value ?? 0
        let offset = fields.firstField(2)?.intValue ?? 0
        return (status == 0, offset, status)
    }

    // MARK: - Weather

    static func buildWeatherSync(report: WeatherReport, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeString(fieldNumber: 1, value: report.cityName)
        w.writeInt32(fieldNumber: 2, value: Int32(report.currentTempC))
        w.writeUInt32(fieldNumber: 3, value: report.condition.xiaomiWeatherCode)
        w.writeInt32(fieldNumber: 4, value: Int32(report.humidity))
        w.writeInt32(fieldNumber: 5, value: Int32(report.aqi))
        w.writeUInt32(fieldNumber: 6, value: UInt32(max(0, Int64(report.updatedAt.timeIntervalSince1970))))

        for forecast in report.forecasts.prefix(5) {
            w.writeMessage(fieldNumber: 7) { fw in
                fw.writeUInt32(fieldNumber: 1, value: UInt32(max(0, Int64(forecast.date.timeIntervalSince1970))))
                fw.writeInt32(fieldNumber: 2, value: Int32(forecast.minTempC))
                fw.writeInt32(fieldNumber: 3, value: Int32(forecast.maxTempC))
                fw.writeUInt32(fieldNumber: 4, value: forecast.condition.xiaomiWeatherCode)
            }
        }
        return WearPacket(type: .weather, subtype: WearSubtype.syncWeather, packetId: packetId, payload: w.data)
    }

    // MARK: - Alarms / Clock

    static func buildGetAlarms(packetId: UInt32 = 0) -> WearPacket {
        WearPacket(type: .clock, subtype: WearSubtype.getAlarms, packetId: packetId)
    }

    static func buildSetAlarms(alarms: [BandAlarm], packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        for alarm in alarms {
            var bitmask: UInt32 = 0
            for day in alarm.repeatDays where (1...7).contains(day) {
                bitmask |= (1 << (day - 1))
            }
            w.writeMessage(fieldNumber: 1) { aw in
                aw.writeInt32(fieldNumber: 1, value: Int32(alarm.index))
                aw.writeInt32(fieldNumber: 2, value: Int32(alarm.hour))
                aw.writeInt32(fieldNumber: 3, value: Int32(alarm.minute))
                aw.writeBool(fieldNumber: 4, value: alarm.isEnabled)
                aw.writeUInt32(fieldNumber: 5, value: bitmask)
                aw.writeString(fieldNumber: 6, value: alarm.label)
                aw.writeBool(fieldNumber: 7, value: alarm.smartWake)
            }
        }
        return WearPacket(type: .clock, subtype: WearSubtype.setAlarms, packetId: packetId, payload: w.data)
    }

    static func parseAlarms(_ packet: WearPacket) throws -> [BandAlarm] {
        var reader = ProtobufReader(data: packet.payload)
        let fields = try reader.readFields()
        var alarms: [BandAlarm] = []
        for field in fields.allFields(1) {
            let nested = try field.nestedFields()
            let index = nested.firstField(1)?.intValue ?? alarms.count
            let hour = nested.firstField(2)?.intValue ?? 7
            let minute = nested.firstField(3)?.intValue ?? 0
            let isEnabled = nested.firstField(4)?.boolValue ?? false
            let bitmask = nested.firstField(5)?.uint32Value ?? 0
            let label = nested.firstField(6)?.stringValue ?? "Báo thức"
            let smartWake = nested.firstField(7)?.boolValue ?? false
            var repeatDays: Set<Int> = []
            for day in 1...7 {
                if (bitmask & (1 << (day - 1))) != 0 {
                    repeatDays.insert(day)
                }
            }
            alarms.append(BandAlarm(
                index: index,
                hour: hour,
                minute: minute,
                isEnabled: isEnabled,
                repeatDays: repeatDays,
                label: label,
                smartWake: smartWake
            ))
        }
        return alarms
    }

    // MARK: - Notifications

    static func buildNotificationSettings(prefs: DevicePreferences, packetId: UInt32 = 0) -> WearPacket {
        var w = ProtobufWriter()
        w.writeBool(fieldNumber: 1, value: prefs.callAlerts)
        w.writeBool(fieldNumber: 2, value: prefs.messageAlerts)
        w.writeBool(fieldNumber: 3, value: prefs.appAlerts)
        return WearPacket(type: .notify, subtype: WearSubtype.setNotificationSettings, packetId: packetId, payload: w.data)
    }
}
