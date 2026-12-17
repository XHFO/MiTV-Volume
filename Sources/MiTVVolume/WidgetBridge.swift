import AppKit
import Foundation
import VolumeCore
import WidgetKit

/// Publishes scene state to the App Group and reloads WidgetKit timelines (macOS 26+).
@MainActor
enum WidgetBridge {
    private final class DarwinObserverToken: @unchecked Sendable {
        static let shared = DarwinObserverToken()
    }

    private static var lastSnapshot: WidgetSnapshot?

    static func publish(from model: ControlPanelModel) {
        guard #available(macOS 26.0, *) else { return }
        let sources = model.sourceInputs.map { input in
            var source = WidgetSnapshot.Source(
                id: input.identifier,
                name: model.displayName(for: input),
                presetRaw: model.preset(for: input.identifier)?.rawValue
            )
            source.symbol = model.displaySymbol(for: input)
            source.switchable = model.switchableInputs.contains { $0.id == input.id }
            return source
        }
        let message: String
        if !model.xhflowPaired {
            message = model.xhflowHost == nil ? "请先选择电视" : "正在连接 XH 光流…"
        } else if sources.isEmpty {
            message = "等待信号源列表…"
        } else if !model.sceneMessage.isEmpty {
            message = model.sceneMessage
        } else if model.syncEnabledOnTV {
            message = "同步中"
        } else {
            message = "点击切换场景"
        }
        let activeName: String? = {
            guard let id = model.activeSourceID else { return nil }
            return sources.first(where: { $0.id == id })?.name
        }()
        var snapshot = WidgetSnapshot(
            xhflowPaired: model.xhflowPaired,
            activeSourceID: model.activeSourceID,
            activeSourceName: activeName,
            activeSceneRaw: model.activeScene?.rawValue,
            syncEnabledOnTV: model.syncEnabledOnTV,
            sources: sources,
            statusMessage: message,
            updatedAt: Date()
        )
        snapshot.computerInputID = model.computerInputID
        snapshot.inputHost = model.xhflowHost
        snapshot.inputFeedback = model.inputFeedback
        if let lastSnapshot {
            snapshot.updatedAt = lastSnapshot.updatedAt
            if snapshot == lastSnapshot { return }
            snapshot.updatedAt = Date()
        }
        lastSnapshot = snapshot
        snapshot.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetInputRequest.kind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetAppGroup.widgetKind)
    }

    static func installPendingBindObserver(handler: @escaping @MainActor () -> Void) {
        guard #available(macOS 26.0, *) else { return }

        // Darwin notify requires a non-nil observer pointer; nil is silently unreliable.
        let token = DarwinObserverToken.shared
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(token).toOpaque(),
            { _, _, _, _, _ in
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .mitvPendingSceneBind, object: nil)
                }
            },
            WidgetAppGroup.pendingBindNotification,
            nil,
            .deliverImmediately
        )

        DistributedNotificationCenter.default().addObserver(
            forName: SceneWidgetHub.distributedPendingBindName,
            object: nil,
            queue: .main
        ) { _ in
            NotificationCenter.default.post(name: .mitvPendingSceneBind, object: nil)
        }

        NotificationCenter.default.addObserver(
            forName: .mitvPendingSceneBind,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                handler()
            }
        }

        // openAppWhenRun may only activate an already-running LSUIElement app.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                handler()
            }
        }
    }
}

extension Notification.Name {
    static let mitvPendingSceneBind = Notification.Name("local.xh.MiTVVolume.pendingSceneBindLocal")
}
