import Foundation
import RoyalVNCKit

private final class SilentLogger: VNCLogger {
    var isDebugLoggingEnabled = false
    func logDebug(_ message: @autoclosure () -> String) {}
    func logInfo(_ message: String) {}
    func logWarning(_ message: String) {}
    func logError(_ message: String) {}
}

// One shared connection, ending on the first frame. No clipboard or input.
final class ScreenProbe: VNCConnectionDelegate {
    private let client: VNCConnection
    private var credential: VNCUsernamePasswordCredential?
    private var requestedARD = false
    private var result: ((String) -> Void)?

    init(host: String, username: String, password: String) {
        credential = VNCUsernamePasswordCredential(username: username, password: password)
        let settings = VNCConnection.Settings(isDebugLoggingEnabled: false,
            hostname: host, port: 5900, isShared: true, isScalingEnabled: false,
            useDisplayLink: false, inputMode: .none, isClipboardRedirectionEnabled: false,
            colorDepth: .depth24Bit, frameEncodings: .default)
        client = VNCConnection(settings: settings, logger: SilentLogger())
    }

    func start(_ callback: @escaping (String) -> Void) {
        result = callback
        client.delegate = self
        client.connect()
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            self?.finish("timeout")
        }
    }

    private func finish(_ status: String) {
        guard let callback = result else { return }
        result = nil
        credential = nil
        client.disconnect()
        callback(status)
    }

    func connection(_ connection: VNCConnection, credentialFor type: VNCAuthenticationType,
                    completion: @escaping (VNCCredential?) -> Void) {
        DispatchQueue.main.async {
            guard type == .appleRemoteDesktop, let value = self.credential else {
                completion(nil)
                self.finish("unsupported")
                return
            }
            self.requestedARD = true
            self.credential = nil
            completion(value)
        }
    }

    func connection(_ connection: VNCConnection, stateDidChange state: VNCConnection.ConnectionState) {
        DispatchQueue.main.async {
            if state.status == .connected && !self.requestedARD {
                self.finish("unsupported")
            } else if state.status == .disconnected {
                let error = state.error as? VNCError
                self.finish(error?.isAuthenticationError == true ? "authentication" :
                    (self.requestedARD ? "sessionClosed" : "unreachable"))
            }
        }
    }

    func connection(_ connection: VNCConnection, didUpdateFramebuffer framebuffer: VNCFramebuffer,
                    x: UInt16, y: UInt16, width: UInt16, height: UInt16) {
        guard width > 0, height > 0 else { return }
        DispatchQueue.main.async { self.finish(self.requestedARD ? "frame" : "unsupported") }
    }

    func connection(_ connection: VNCConnection, didCreateFramebuffer framebuffer: VNCFramebuffer) {}
    func connection(_ connection: VNCConnection, didResizeFramebuffer framebuffer: VNCFramebuffer) {}
    func connection(_ connection: VNCConnection, didUpdateCursor cursor: VNCCursor) {}
}
