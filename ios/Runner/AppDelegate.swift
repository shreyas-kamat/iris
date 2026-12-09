import AuthenticationServices
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Set before launch finishes, so a tap that launched the app is delivered. FlutterAppDelegate passes each
    // notification on to the plugins that registered as application delegates (IrisPushPlugin among them).
    UNUserNotificationCenter.current().delegate = self
    IrisPushPlugin.registerCategories()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "IrisPushPlugin") {
      IrisPushPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BrowserSignInPlugin") {
      BrowserSignInPlugin.register(with: registrar)
    }
  }

  /// A tap can arrive before the engine (and so IrisPushPlugin) exists; it is held until the plugin registers.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if IrisPushPlugin.shared == nil, IrisPushPlugin.tapArguments(response) != nil {
      IrisPushPlugin.hold(response)
      completionHandler()
      return
    }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }
}

/// Iris's push notifications, over the `iris/push` channel (see lib/data/push/ios_push_channel.dart).
///
/// The server sends to APNs directly; the payload's own fields are under `iris` (`kind`, `session_id`, `event_id`).
/// An approval has category `iris.approval`, whose two buttons need the device unlocked and open Iris, which answers
/// the approval itself. Nothing here logs a notification's content or the token.
final class IrisPushPlugin: NSObject, FlutterPlugin {
  static let approvalCategory = "iris.approval"
  private static let actions: Set<String> = ["once", "deny"]

  /// The registered instance, once the engine is up.
  static private(set) var shared: IrisPushPlugin?
  private static var heldBeforeEngine: [[String: Any]] = []

  private let channel: FlutterMethodChannel
  private var token: String?
  private var foregroundChat: String?
  private var dartReady = false
  private var pending: [[String: Any]] = []

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "iris/push", binaryMessenger: registrar.messenger())
    let instance = IrisPushPlugin(channel: channel)
    instance.pending = heldBeforeEngine
    heldBeforeEngine = []
    shared = instance
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addApplicationDelegate(instance)
  }

  static func registerCategories() {
    let options: UNNotificationActionOptions = [.authenticationRequired, .foreground]
    let approval = UNNotificationCategory(
      identifier: approvalCategory,
      actions: [
        UNNotificationAction(identifier: "once", title: "Approve once", options: options),
        UNNotificationAction(identifier: "deny", title: "Deny", options: options),
      ],
      intentIdentifiers: [],
      options: []
    )
    UNUserNotificationCenter.current().setNotificationCategories([approval])
  }

  static func hold(_ response: UNNotificationResponse) {
    if let arguments = tapArguments(response) { heldBeforeEngine.append(arguments) }
  }

  /// What Dart gets for a tap: the notice's `iris` fields, the button pressed (only `once` / `deny`), and for an
  /// approval the text it showed, to pick the right one when two are waiting. Nil for a notification not from Iris.
  static func tapArguments(_ response: UNNotificationResponse) -> [String: Any]? {
    let content = response.notification.request.content
    guard let iris = content.userInfo["iris"] as? [String: Any] else { return nil }
    var arguments = iris
    if actions.contains(response.actionIdentifier) {
      arguments["action"] = response.actionIdentifier
    }
    if content.categoryIdentifier == approvalCategory, !content.body.isEmpty {
      arguments["command"] = content.body
    }
    return arguments
  }

  // MARK: Dart → iOS

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "requestPermission":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
        DispatchQueue.main.async {
          if granted { UIApplication.shared.registerForRemoteNotifications() }
          result(granted)
        }
      }
    case "token":
      result(token)
    case "setForegroundChat":
      foregroundChat = call.arguments as? String
      result(nil)
    case "ready":
      dartReady = true
      let held = pending
      pending = []
      for arguments in held { channel.invokeMethod("tap", arguments: arguments) }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: APNs registration

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
    token = hex
    channel.invokeMethod("token", arguments: hex)
  }

  func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    channel.invokeMethod("tokenError", arguments: (error as NSError).code)
  }

  // MARK: Notifications (passed on by FlutterAppDelegate)

  /// No banner for the chat on screen: the person is reading it. A notification not from Iris is left to others.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    guard let iris = notification.request.content.userInfo["iris"] as? [String: Any] else { return }
    let session = iris["session_id"] as? String
    if let session, session == foregroundChat {
      completionHandler([])
    } else {
      completionHandler([.banner, .list, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    guard let arguments = IrisPushPlugin.tapArguments(response) else { return }
    if dartReady {
      channel.invokeMethod("tap", arguments: arguments)
    } else {
      pending.append(arguments)
    }
    completionHandler()
  }
}

/// Browser sign-in, over the `iris/browser_sign_in` channel (see lib/data/net/browser_channel.dart).
///
/// Only the browser lives here: an `ASWebAuthenticationSession` showing the dashboard's sign-in page. The page
/// redirects to Iris's own `127.0.0.1` listener in Dart, never to the callback scheme, so the session never completes
/// with a URL; Dart calls `close` once the code has arrived. The code, the PKCE verifier and the tokens never pass
/// through here.
///
/// - `open {url}` answers `closed` once Iris closed the sheet, or `dismissed` when the user did (Cancel). A sheet that
///   cannot start is the error `browser_failed`.
/// - `close` cancels the session; its completion then answers `closed`.
final class BrowserSignInPlugin: NSObject, FlutterPlugin, ASWebAuthenticationPresentationContextProviding {
  /// Never redirected to (see above); the session needs some scheme to listen for.
  private static let callbackScheme = "iris-browser-sign-in"

  private var session: ASWebAuthenticationSession?
  private var pending: FlutterResult?
  private var closing = false
  /// Which open a completion belongs to: a cancelled older session must not answer a newer one.
  private var generation = 0

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "iris/browser_sign_in", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(BrowserSignInPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "open":
      let text = (call.arguments as? [String: Any])?["url"] as? String
      open(text.flatMap(URL.init(string:)), result: result)
    case "close":
      if let session, pending != nil {
        closing = true
        session.cancel()
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func open(_ url: URL?, result: @escaping FlutterResult) {
    guard let url, url.scheme == "https" || url.scheme == "http" else {
      result(FlutterError(code: "browser_failed", message: "Not a web address", details: nil))
      return
    }
    // One sign-in at a time; an older one that never heard back is over.
    if let old = session {
      session = nil
      old.cancel()
      finish("dismissed")
    }
    generation += 1
    let mine = generation
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: Self.callbackScheme) {
      [weak self] _, error in
      DispatchQueue.main.async {
        guard let self, self.generation == mine else { return }
        self.completed(error)
      }
    }
    // Share the browser's cookies, so a provider the person is already signed in to does not ask again.
    session.prefersEphemeralWebBrowserSession = false
    session.presentationContextProvider = self
    pending = result
    closing = false
    self.session = session
    if !session.start() {
      self.session = nil
      pending = nil
      result(FlutterError(code: "browser_failed", message: "The sign-in sheet did not start", details: nil))
    }
  }

  /// The session ended. With the loopback redirect it only ends by being cancelled: by Iris (`close`) or by the user.
  private func completed(_ error: Error?) {
    session = nil
    if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
      finish(closing ? "closed" : "dismissed")
    } else if error != nil {
      fail()
    } else {
      // A redirect to the callback scheme, which nothing sends: Iris did not ask for it, so treat it as the user's.
      finish(closing ? "closed" : "dismissed")
    }
  }

  private func finish(_ outcome: String) {
    let result = pending
    pending = nil
    closing = false
    result?(outcome)
  }

  private func fail() {
    let result = pending
    pending = nil
    closing = false
    result?(FlutterError(code: "browser_failed", message: "The sign-in sheet failed", details: nil))
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
  }
}
