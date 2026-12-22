import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var screenProbe: ScreenProbe?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MacScreen") else { return }
    let channel = FlutterMethodChannel(name: "ssh_client/mac_screen",
                                       binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "probe", let self else {
        reply(FlutterMethodNotImplemented)
        return
      }
      guard self.screenProbe == nil else { reply("busy"); return }
      guard let args = call.arguments as? [String: String],
            let host = args["hostname"], !host.isEmpty,
            let username = args["username"], !username.isEmpty,
            let password = args["password"], !password.isEmpty else {
        reply("invalid")
        return
      }
      let probe = ScreenProbe(host: host, username: username, password: password)
      self.screenProbe = probe
      probe.start { [weak self] status in
        self?.screenProbe = nil
        reply(status)
      }
    }
  }
}
