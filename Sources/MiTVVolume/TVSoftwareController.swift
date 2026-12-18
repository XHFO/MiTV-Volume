import AppKit
import VolumeCore

/// Owned by the menu model so Finder, a TV confirmation prompt, or closing
/// the status panel does not discard installation progress.
@MainActor final class TVSoftwareController: ObservableObject {
    @Published private(set) var installed: String?
    @Published private(set) var inspected = false
    @Published private(set) var published: XHFlowRelease?
    @Published private(set) var checking = false
    @Published private(set) var checkError = ""
    @Published private(set) var operation = ""
    @Published private(set) var result = ""
    @Published private(set) var failure = ""
    @Published private(set) var hasADB = TVInstaller.available
    private let bundled = Bundle.main.url(forResource: TVSoftwarePackage.bundledFile, withExtension: nil)
    private var lastCheck: Date?
    private var host: String?
    private var tv: DiscoveredTV?
    private var targetID = UUID()
    private var probe: Task<Void, Never>?
    private var job: Task<Void, Never>?

    var busy: Bool { !operation.isEmpty }
    var package: TVSoftwarePackage? { .preferred(bundled: bundled, published: published) }
    var update: Bool { package?.isUpdate(from: installed) == true }
    var selectedTV: DiscoveredTV? { tv?.host == host ? tv : nil }
    var knownConflict: Bool { package?.requiresMigration(from: installed) == true }

    func select(host: String?, tv: DiscoveredTV?) {
        guard host != self.host || tv != self.tv else { return }
        targetID = UUID()
        probe?.cancel()
        job?.cancel()
        self.host = host
        self.tv = tv
        installed = nil
        inspected = false
        result = ""
        failure = ""
    }

    func receive(host: String, version: String?) {
        guard host == self.host, let version, installed != version else { return }
        installed = version
        inspected = false
    }

    func open(token: String, companion: String) {
        refreshTools()
        checkIfDue()
        guard let host, !busy else { return }
        probe?.cancel()
        let id = targetID
        probe = Task {
            guard let version = try? await XHFlowClient.softwareVersion(host: host, token: token, companionToken: companion),
                  !Task.isCancelled, id == targetID, !inspected else { return }
            receive(host: host, version: version)
        }
    }

    func checkIfDue(force: Bool = false) {
        guard !checking, !busy, force || lastCheck.map({ Date().timeIntervalSince($0) > 86400 }) != false else { return }
        checking = true
        checkError = ""
        lastCheck = Date()
        Task {
            defer { checking = false }
            do {
                published = try await XHFlowRelease.latest()
            } catch {
                checkError = "未能检查 GitHub 正式版，请检查网络后重试。"
            }
        }
    }

    func refreshTools() { hasADB = TVInstaller.available }

    func showToolsDirectory() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Android/sdk", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dir)
        } catch { failure = "无法打开工具目录。请检查 Mac 文件访问权限。" }
    }

    private func begin(_ label: String, work: @escaping @MainActor () async throws -> String) {
        guard !busy else { return }
        failure = ""
        result = ""
        operation = label
        let id = targetID
        job = Task {
            defer { operation = ""; job = nil }
            do {
                let message = try await work()
                if id == targetID { result = message }
            } catch {
                if id == targetID { failure = error.localizedDescription }
            }
        }
    }

    private func verify(_ device: DiscoveredTV) async throws {
        guard device == selectedTV,
              let found = await TVDiscovery.probe(host: device.host, session: TVDiscovery.session()),
              TVDiscovery.matching([found], identity: device.identity, previousHost: device.host,
                                   previousName: device.name) != nil else {
            throw VolumeError("无法核对所选电视。请检查本地网络权限，并重新选择电视。")
        }
        try Task.checkCancellation()
    }

    func inspect() {
        guard let device = selectedTV, !busy else { return }
        inspected = false
        probe?.cancel()
        begin("请在电视上确认本次调试连接…") {
            try await self.verify(device)
            let version: String?
            do { version = try await TVInstaller.inspect(host: device.host) }
            catch {
                await TVInstaller.disconnect(host: device.host)
                throw error
            }
            await TVInstaller.disconnect(host: device.host)
            try Task.checkCancellation()
            self.installed = version
            self.inspected = true
            return version.map { "电视已安装 XH 光流 \($0)。" } ?? "电视尚未安装 XH 光流。"
        }
    }

    private func prepare(_ package: TVSoftwarePackage) async throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("XHFlow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                 attributes: [.posixPermissions: 0o700])
        let file = dir.appendingPathComponent("XHFlow-\(package.version).apk")
        do {
            try await package.materialize(at: file)
            try Task.checkCancellation()
            return file
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    func exportAPK() {
        guard let package else { return }
        begin("正在准备并校验 APK…") {
            let file = try await self.prepare(package)
            NSWorkspace.shared.activateFileViewerSelecting([file])
            return "已在访达中选中 APK。请复制到 U 盘，再插入电视。"
        }
    }

    func install() {
        guard let device = selectedTV, let package, inspected, !checking, !busy, !knownConflict,
              installed == nil || update else { return }
        inspected = false
        begin("正在准备并校验 XH 光流 \(package.version)…") {
            let file = try await self.prepare(package)
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            try await self.verify(device)
            self.operation = "正在安装到 \(device.host)，请确认电视上的提示…"
            do {
                try await TVInstaller.install(host: device.host, apk: file, version: package.version)
            } catch {
                await TVInstaller.disconnect(host: device.host)
                throw error
            }
            await TVInstaller.disconnect(host: device.host)
            try Task.checkCancellation()
            self.installed = package.version
            return "已核对电视版本 \(package.version)。请关闭电视的 ADB 调试，打开 XH 光流并重新连接。"
        }
    }
}
