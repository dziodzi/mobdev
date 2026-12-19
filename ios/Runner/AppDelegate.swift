import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let alerts = ChannelAlerts()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = alerts
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChannelAlerts") {
      alerts.bind(registrar.messenger())
    }
  }

  func openNotification(_ response: UNNotificationResponse) {
    alerts.open(response)
  }
}

private final class ChannelAlerts: NSObject, UNUserNotificationCenterDelegate {
  private var bridge: FlutterMethodChannel?
  private var initial: [String: String]?
  private var listening = false
  private var lastID: String?

  func bind(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "channels/alerts", binaryMessenger: messenger)
    bridge = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let center = UNUserNotificationCenter.current()
      let args = call.arguments as? [String: String] ?? [:]
      switch call.method {
      case "ready":
        self.listening = true
        result(self.initial)
        self.initial = nil
      case "permission":
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
          DispatchQueue.main.async { result(granted) }
        }
      case "show":
        let content = UNMutableNotificationContent()
        content.title = args["room"] ?? ""
        content.body = args["body"] ?? ""
        content.sound = .default
        content.userInfo = args
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center.add(request) { error in
          DispatchQueue.main.async { result(error == nil) }
        }
      case "clear":
        center.getDeliveredNotifications { list in
          let ids = list.map { $0.request }.filter {
            $0.content.userInfo["account"] as? String == args["account"]
          }.map { $0.identifier }
          center.removeDeliveredNotifications(withIdentifiers: ids)
          DispatchQueue.main.async { result(nil) }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  func open(_ response: UNNotificationResponse) {
    let request = response.notification.request
    guard request.identifier != lastID,
          let info = request.content.userInfo as? [String: String] else { return }
    lastID = request.identifier
    if listening { bridge?.invokeMethod("open", arguments: info) }
    else { initial = info }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter,
      willPresent notification: UNNotification,
      withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
    if #available(iOS 14.0, *) { completion([.banner, .list, .sound]) }
    else { completion([.alert, .sound]) }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter,
      didReceive response: UNNotificationResponse,
      withCompletionHandler completion: @escaping () -> Void) {
    DispatchQueue.main.async {
      self.open(response)
      completion()
    }
  }
}
