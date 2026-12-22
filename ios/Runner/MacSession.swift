import Foundation
import RoyalVNCKit

private final class SilentLogger: VNCLogger {
    var isDebugLoggingEnabled = false
    func logDebug(_ message: @autoclosure () -> String) {}
    func logInfo(_ message: String) {}
    func logWarning(_ message: String) {}
    func logError(_ message: String) {}
}

import UIKit
import Flutter

final class MacViewFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    init(_ messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
    }

    func create(withFrame frame: CGRect, viewIdentifier id: Int64,
                arguments args: Any?) -> FlutterPlatformView {
        MacSession(frame: frame, channel: FlutterMethodChannel(
            name: "ssh_client/screen/\(id)", binaryMessenger: messenger))
    }
}

final class MacSession: NSObject, FlutterPlatformView, VNCConnectionDelegate {
    private let canvas: MacCanvas
    private let channel: FlutterMethodChannel
    private var client: VNCConnection?
    private var credential: VNCUsernamePasswordCredential?
    private var requestedARD = false
    private var ready = false
    private var pendingImage = false

    init(frame: CGRect, channel: FlutterMethodChannel) {
        self.channel = channel
        canvas = MacCanvas(frame: frame)
        super.init()
        channel.setMethodCallHandler { [weak self] call, reply in
            guard let self else { reply(nil); return }
            switch call.method {
            case "connect":
                guard let args = call.arguments as? [String: String],
                      let host = args["hostname"], !host.isEmpty,
                      let username = args["username"], !username.isEmpty,
                      let password = args["password"], !password.isEmpty else {
                    reply(FlutterError(code: "invalid", message: nil, details: nil))
                    return
                }
                self.start(host: host, username: username, password: password)
            case "stop": self.stop()
            case "keyboard": self.canvas.toggleKeyboard()
            default: reply(FlutterMethodNotImplemented); return
            }
            reply(nil)
        }
    }

    func view() -> UIView { canvas }

    deinit {
        channel.setMethodCallHandler(nil)
        stop()
    }

    private func start(host: String, username: String, password: String) {
        stop()
        credential = VNCUsernamePasswordCredential(username: username, password: password)
        let settings = VNCConnection.Settings(isDebugLoggingEnabled: false,
            hostname: host, port: 5900, isShared: true, isScalingEnabled: false,
            useDisplayLink: false, inputMode: .forwardAllKeyboardShortcutsAndHotKeys,
            isClipboardRedirectionEnabled: false, colorDepth: .depth24Bit, frameEncodings: .default)
        let connection = VNCConnection(settings: settings, logger: SilentLogger())
        client = connection
        connection.delegate = self
        connection.connect()
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self, weak connection] in
            guard let self, let connection, self.client === connection, !self.ready else { return }
            self.fail(self.requestedARD ? "timeout" : "unreachable")
        }
    }

    private func stop() {
        let old = client
        client = nil
        credential = nil
        requestedARD = false
        ready = false
        pendingImage = false
        canvas.clear()
        old?.delegate = nil
        old?.disconnect()
    }

    private func fail(_ status: String) {
        stop()
        channel.invokeMethod("status", arguments: status)
    }

    func connection(_ connection: VNCConnection, credentialFor type: VNCAuthenticationType,
                    completion: @escaping (VNCCredential?) -> Void) {
        DispatchQueue.main.async {
            guard self.client === connection else { completion(nil); return }
            guard type == .appleRemoteDesktop, let value = self.credential else {
                completion(nil)
                self.fail("unsupported")
                return
            }
            self.requestedARD = true
            self.credential = nil
            completion(value)
        }
    }

    func connection(_ connection: VNCConnection, stateDidChange state: VNCConnection.ConnectionState) {
        DispatchQueue.main.async {
            guard self.client === connection else { return }
            if state.status == .connected && !self.requestedARD {
                self.fail("unsupported")
            } else if state.status == .disconnected {
                if let error = state.error as? VNCError,
                   case .authentication(.securityHandshakingFailed) = error {
                    self.fail("authentication")
                } else {
                    self.fail(self.requestedARD ? "closed" : "unreachable")
                }
            }
        }
    }

    func connection(_ connection: VNCConnection, didUpdateFramebuffer framebuffer: VNCFramebuffer,
                    x: UInt16, y: UInt16, width: UInt16, height: UInt16) {
        guard width > 0, height > 0 else { return }
        DispatchQueue.main.async {
            guard self.client === connection, self.requestedARD, !self.pendingImage else { return }
            self.pendingImage = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.033) { [weak self] in
                guard let self, self.client === connection else { return }
                self.pendingImage = false
                guard let image = connection.framebuffer?.cgImage else { return }
                self.canvas.display(image, connection)
                if !self.ready {
                    self.ready = true
                    self.channel.invokeMethod("status", arguments: "ready")
                }
            }
        }
    }

    func connection(_ connection: VNCConnection, didCreateFramebuffer framebuffer: VNCFramebuffer) {}
    func connection(_ connection: VNCConnection, didResizeFramebuffer framebuffer: VNCFramebuffer) {}
    func connection(_ connection: VNCConnection, didUpdateCursor cursor: VNCCursor) {}
}

// A single finger pans the zoomed desktop. Hold to drag, two fingers scroll remotely.
private final class MacCanvas: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate, UIKeyInput {
    private let desktop = UIImageView()
    private weak var client: VNCConnection?
    private var viewport = CGSize.zero
    private var draggingRemote = false
    private var lastPoint = CGPoint.zero
    private var accumulator: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        delegate = self
        contentInsetAdjustmentBehavior = .never
        panGestureRecognizer.maximumNumberOfTouches = 1
        addSubview(desktop)
        let tap = UITapGestureRecognizer(target: self, action: #selector(click))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(dragRemote))
        hold.minimumPressDuration = 0.35
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(wheel))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        scroll.delegate = self
        addGestureRecognizer(tap)
        addGestureRecognizer(hold)
        addGestureRecognizer(scroll)
    }

    required init?(coder: NSCoder) { nil }

    func display(_ image: CGImage, _ connection: VNCConnection) {
        client = connection
        desktop.image = UIImage(cgImage: image)
        let size = CGSize(width: image.width, height: image.height)
        if desktop.bounds.size != size {
            minimumZoomScale = 0.001
            maximumZoomScale = 8
            zoomScale = 1
            desktop.frame = CGRect(origin: .zero, size: size)
            contentSize = size
            viewport = .zero
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = desktop.bounds.size
        guard size.width > 0, bounds.width > 0, bounds.height > 0,
              viewport != bounds.size else { return }
        viewport = bounds.size
        let fit = min(bounds.width / size.width, bounds.height / size.height)
        maximumZoomScale = max(4, fit * 6)
        minimumZoomScale = fit
        zoomScale = fit
        centerDesktop()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { desktop }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerDesktop() }

    private func centerDesktop() {
        desktop.center = CGPoint(x: max(contentSize.width, bounds.width) / 2,
                                 y: max(contentSize.height, bounds.height) / 2)
    }

    func clear() {
        resignFirstResponder()
        if draggingRemote { releaseMouse() }
        client = nil
        desktop.image = nil
        viewport = .zero
    }

    @objc private func click(_ sender: UITapGestureRecognizer) {
        let p = sender.location(in: desktop)
        guard desktop.bounds.contains(p) else { return }
        client?.mouseButtonDown(.left, x: UInt16(p.x), y: UInt16(p.y))
        client?.mouseButtonUp(.left, x: UInt16(p.x), y: UInt16(p.y))
    }

    private func releaseMouse() {
        client?.mouseButtonUp(.left, x: UInt16(lastPoint.x), y: UInt16(lastPoint.y))
        draggingRemote = false
    }

    @objc private func dragRemote(_ sender: UILongPressGestureRecognizer) {
        let p = sender.location(in: desktop)
        if desktop.bounds.contains(p) {
            lastPoint = p
            if sender.state == .began {
                draggingRemote = true
                client?.mouseButtonDown(.left, x: UInt16(p.x), y: UInt16(p.y))
            } else if draggingRemote && sender.state == .changed {
                client?.mouseMove(x: UInt16(p.x), y: UInt16(p.y))
            }
        }
        if draggingRemote && [.ended, .failed, .cancelled].contains(sender.state) { releaseMouse() }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other === pinchGestureRecognizer
    }

    @objc private func wheel(_ sender: UIPanGestureRecognizer) {
        if let pinch = pinchGestureRecognizer, [.began, .changed].contains(pinch.state) {
            sender.setTranslation(.zero, in: self)
            return
        }
        if sender.state == .began { accumulator = 0 }
        accumulator += sender.translation(in: self).y
        sender.setTranslation(.zero, in: self)
        let p = sender.location(in: desktop)
        guard desktop.bounds.contains(p), abs(accumulator) >= 18 else { return }
        client?.mouseWheel(accumulator < 0 ? .down : .up, x: UInt16(p.x), y: UInt16(p.y),
                           steps: UInt32(min(8, abs(accumulator) / 18)))
        accumulator.formTruncatingRemainder(dividingBy: 18)
    }

    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }
    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no

    func toggleKeyboard() {
        if isFirstResponder { resignFirstResponder() } else { becomeFirstResponder() }
    }

    func deleteBackward() { send(.delete) }
    func insertText(_ text: String) {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 10, 13: send(.return)
            case 9: send(.tab)
            case 32...255: send(VNCKeyCode(scalar.value))
            default: send(VNCKeyCode(0x01000000 | scalar.value))
            }
        }
    }

    private func send(_ key: VNCKeyCode) {
        client?.keyDown(key)
        client?.keyUp(key)
    }
}
