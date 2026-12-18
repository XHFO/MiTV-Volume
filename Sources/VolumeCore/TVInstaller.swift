import Foundation

/// Only invoked from an explicit TV installation flow. Normal pairing and
/// status refreshes must not start ADB or open a connection to the TV.
public enum TVInstaller {
    private static var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent("Library/Android/sdk/platform-tools/adb"),
            URL(fileURLWithPath: "/opt/homebrew/bin/adb"),
            URL(fileURLWithPath: "/usr/local/bin/adb")
        ].first { FileManager.default.isExecutableFile(atPath: $0.path) &&
            (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    }

    public static var available: Bool { executable != nil }

    public static func inspect(host: String) async throws -> String? {
        try await Session(host: host, executable: executable).inspect()
    }

    /// The caller supplies an already verified XHFlow release asset.
    public static func install(host: String, apk: URL, version: String) async throws {
        try await Session(host: host, executable: executable).install(apk: apk, version: version)
    }

    public static func disconnect(host: String) async {
        guard let session = try? Session(host: host, executable: executable) else { return }
        // Even a cancelled installation may have opened a connection.
        await Task.detached { await session.disconnect() }.value
    }

    struct Session: Sendable {
        private let executable: URL
        private let authorizationWait: Duration
        let serial: String
        private let package = "net.xhfo.tvwled"

        init(host: String, executable: URL?, authorizationWait: Duration = .seconds(20)) throws {
            let parts = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
            guard parts.count == 4, parts.map(String.init).joined(separator: ".") == host,
                  parts[0] == 10 || (parts[0] == 172 && (16...31).contains(parts[1])) ||
                      (parts[0] == 192 && parts[1] == 168),
                  parts[3] != 0, parts[3] != 255 else {
                throw VolumeError("请先选择局域网内的电视，核对电视设置中显示的 IPv4 地址。")
            }
            guard let executable else {
                throw VolumeError("找不到 ADB。请先安装 Google 官方 Android SDK Platform-Tools。")
            }
            self.executable = executable
            self.authorizationWait = authorizationWait
            serial = "\(host):5555"
        }

        private struct AuthorizationPending: LocalizedError {
            var errorDescription: String? { "请在电视上确认这台 Mac 的调试授权，然后重试。" }
        }

        func inspect() async throws -> String? {
            do {
                let connection = try await run(["connect", serial])
                guard connection.contains("connected to \(serial)") else { throw connectionError }
                try await checkDevice()
            } catch let pending as AuthorizationPending {
                // Keep this transport alive while the user accepts the TV prompt.
                // Reconnecting would reset the challenge on some Android builds.
                let deadline = ContinuousClock.now.advanced(by: authorizationWait)
                while true {
                    let remaining = ContinuousClock.now.duration(to: deadline)
                    guard remaining > .zero else { throw pending }
                    try await Task.sleep(for: min(.milliseconds(750), remaining))
                    let budget = ContinuousClock.now.duration(to: deadline)
                    guard budget > .zero else { throw pending }
                    do {
                        try await checkDevice(timeout: min(budget, .seconds(4)))
                        break
                    } catch is AuthorizationPending { continue }
                }
            }
            return try await installedVersion()
        }

        private func checkDevice(timeout: Duration = .seconds(4)) async throws {
            let state = try await run(["-s", serial, "get-state"], timeout: timeout)
            guard state == "device" else { throw connectionError }
        }

        func install(apk: URL, version: String) async throws {
            guard XHFlowRelease.compare(version, version) == .orderedSame,
                  apk.isFileURL, apk.pathExtension.lowercased() == "apk",
                  let info = try? apk.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) > 0 else {
                throw VolumeError("XH 光流安装包不可用，请重新获取。")
            }
            // Refresh immediately before install, even after a successful inspection.
            if let current = try await inspect() {
                guard let order = XHFlowRelease.compare(current, version) else {
                    throw VolumeError("无法比较电视端版本，请在电视上核对 XH 光流版本。")
                }
                guard order == .orderedAscending else {
                    throw VolumeError("电视已安装 XH 光流 \(current)，无需重复安装或降级。")
                }
            }
            let response = try await run(["-s", serial, "install", "-r", apk.path], timeout: .seconds(120))
            guard response.split(whereSeparator: \.isNewline).contains("Success") else {
                throw VolumeError("安装未得到电视确认，请检查电视上的安装提示。")
            }
            guard let actual = try await installedVersion(),
                  XHFlowRelease.compare(actual, version) == .orderedSame else {
                throw VolumeError("安装后未检测到 XH 光流 \(version)，请在电视上核对版本后重试。")
            }
        }

        func disconnect() async {
            _ = try? await run(["disconnect", serial], timeout: .seconds(4))
        }

        private func installedVersion() async throws -> String? {
            let output = try await run(["-s", serial, "shell", "dumpsys", "package", package])
            let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            if lines.contains("Unable to find package: \(package)") { return nil }
            guard lines.contains(where: { $0.hasPrefix("Package [\(package)]") }),
                  let field = lines.first(where: { $0.hasPrefix("versionName=") }) else {
                throw VolumeError("电视未返回 XH 光流的安装信息，请在电视应用管理中核对。")
            }
            let version = String(field.dropFirst("versionName=".count))
            guard XHFlowRelease.compare(version, version) != nil else {
                throw VolumeError("电视端版本格式无法识别，请手动核对 XH 光流版本。")
            }
            return version
        }

        private var connectionError: VolumeError {
            VolumeError("无法连接 \(serial)。确认电视与 Mac 在同一网络，且电视已允许网络 ADB 调试（端口 5555）。")
        }

        private func validate(_ text: String, success: Bool) throws {
            let message = text.lowercased()
            if message.contains("unauthorized") || message.contains("failed to authenticate") {
                throw AuthorizationPending()
            }
            if message.contains("install_failed_update_incompatible") || message.contains("signatures do not match") {
                throw VolumeError("安装包签名与电视上的版本不同。请先导出配置，再获取同签名版本。未卸载原应用。")
            }
            if message.contains("install_failed_version_downgrade") {
                throw VolumeError("电视端版本较新，已停止降级。")
            }
            if message.contains("install_failed_user_restricted") {
                throw VolumeError("电视拒绝了安装，请在电视上检查应用安装权限并确认安装提示。")
            }
            if message.contains("install_failed_insufficient_storage") {
                throw VolumeError("电视存储空间不足，请清理空间后重试。")
            }
            if message.contains("install_failed") || message.contains("failure [") {
                throw VolumeError("电视未完成安装，请检查安装权限、可用空间及安装包兼容性。")
            }
            guard success else { throw connectionError }
        }

        /// Spool output to a private temporary file so even a verbose package
        /// report can't block on a full pipe. Never use a shell to build argv.
        private func run(_ arguments: [String], timeout: Duration = .seconds(12)) async throws -> String {
            try Task.checkCancellation()
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
            else { throw VolumeError("无法准备 ADB 临时文件，请检查 Mac 可用空间。") }
            defer { try? FileManager.default.removeItem(at: file) }
            let log = try FileHandle(forUpdating: file)
            defer { try? log.close() }

            let task = Process()
            task.executableURL = executable
            task.arguments = arguments
            task.environment = ProcessInfo.processInfo.environment.filter {
                !["ANDROID_ADB_SERVER_ADDRESS", "ANDROID_ADB_SERVER_PORT", "ADB_SERVER_SOCKET", "ANDROID_SERIAL"].contains($0.key)
            }
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = log
            task.standardError = log
            do { try task.run() } catch {
                throw VolumeError("无法运行 ADB，请检查 Google 官方 Platform-Tools 是否完整且允许在此 Mac 上运行。")
            }
            defer { if task.isRunning { task.terminate() } }
            let deadline = ContinuousClock.now.advanced(by: timeout)
            while task.isRunning {
                guard ContinuousClock.now < deadline else {
                    throw VolumeError("等待电视响应超时。请检查电视授权和 XH 光流版本后重试。")
                }
                try await Task.sleep(for: .milliseconds(75))
            }
            try Task.checkCancellation()
            try log.seek(toOffset: 0)
            let bytes = try log.read(upToCount: 1_048_576) ?? Data()
            let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            try validate(text, success: task.terminationStatus == 0)
            return text
        }
    }
}
