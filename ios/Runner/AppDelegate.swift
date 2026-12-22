import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pickerReply: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MacScreen") else { return }
    registrar.register(MacViewFactory(registrar.messenger()), withId: "ssh_client/screen")
    let channel = FlutterMethodChannel(name: "ssh_client/profiles",
                                       binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "pick", let self else {
        reply(FlutterMethodNotImplemented)
        return
      }
      guard self.pickerReply == nil,
            let controller = UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene })
              .first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController,
            controller.presentedViewController == nil else {
        reply(FlutterError(code: "busy", message: nil, details: nil))
        return
      }
      self.pickerReply = reply
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json])
      picker.delegate = self
      controller.present(picker, animated: true)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pickerReply?(nil)
    pickerReply = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { pickerReply = nil }
    guard let url = urls.first else { pickerReply?(nil); return }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      let file = try FileHandle(forReadingFrom: url)
      defer { try? file.close() }
      let data = try file.read(upToCount: 4097) ?? Data()
      if data.count <= 4096 {
        pickerReply?(String(decoding: data, as: UTF8.self))
      } else {
        pickerReply?(FlutterError(code: "too_large", message: "Profile file exceeds 4 KB", details: nil))
      }
    } catch {
      pickerReply?(FlutterError(code: "read", message: nil, details: nil))
    }
  }
}
