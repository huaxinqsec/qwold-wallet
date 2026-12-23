import Flutter
import CoreNFC
import AudioToolbox
import Security
import LocalAuthentication
import CryptoKit
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var pushProvider: String? {
    // Use the same build setting as Runner.entitlements, not Swift's DEBUG flag.
    switch Bundle.main.object(forInfoDictionaryKey: "WalletAPNSEnvironment") as? String {
    case "development": return "APNS_SANDBOX"
    case "production": return "APNS"
    default: return nil
    }
  }
  private var appLockChannel: FlutterMethodChannel?
  private var protectedDataObserver: NSObjectProtocol?
  private var pushChannel: FlutterMethodChannel?
  private var pushRegistration: FlutterResult?
  private var apnsToken: String?
  private var nfcChannel: WalletNfcChannel?
  private var receiveAddressChannel: ReceiveAddressChannel?
  private var addressBookChannel: AddressBookChannel?
  private var secureStorageChannel: SecureStorageChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    appLockChannel = FlutterMethodChannel(name: "com.huaxin.wallet.qwold/app_lock", binaryMessenger: messenger)
    appLockChannel?.setMethodCallHandler { call, result in
      switch call.method {
      case "setProtection":
        AppLockPrivacy.enabled = call.arguments as? Bool ?? false
        if !AppLockPrivacy.enabled { AppLockPrivacy.hide() }
        result(nil)
      case "privacyReady":
        AppLockPrivacy.hide()
        result(nil)
      case "openSecuritySettings":
        // Apple exposes no public deep link to Face ID enrollment. Open the
        // app's Settings page; Flutter explains how to reach Face ID/Passcode.
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
          result(FlutterError(code: "SETTINGS_UNAVAILABLE", message: "Settings unavailable", details: nil)); return
        }
        UIApplication.shared.open(url, options: [:]) { opened in
          result(opened ? nil : FlutterError(code: "SETTINGS_UNAVAILABLE", message: "Settings unavailable", details: nil))
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
    protectedDataObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
      object: nil, queue: .main
    ) { [weak self] _ in
      self?.addressBookChannel?.endSession()
      self?.receiveAddressChannel?.deviceLocked()
      self?.appLockChannel?.invokeMethod("deviceLocked", arguments: nil)
    }
    pushChannel = FlutterMethodChannel(name: "com.huaxin.wallet.qwold/push", binaryMessenger: messenger)
    pushChannel?.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      guard call.method == "register" else { result(FlutterMethodNotImplemented); return }
      guard let provider = self.pushProvider else {
        result(FlutterError(code: "PUSH_ENVIRONMENT", message: "Missing or invalid APNs signing environment", details: nil)); return
      }
      guard self.pushRegistration == nil else {
        result(FlutterError(code: "PUSH_BUSY", message: "Push registration pending", details: nil)); return
      }
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
        DispatchQueue.main.async {
          guard granted, error == nil else { result(["status": "denied"]); return }
          if let token = self.apnsToken { result(["provider": provider, "token": token]); return }
          self.pushRegistration = result
          UIApplication.shared.registerForRemoteNotifications()
        }
      }
    }
    UNUserNotificationCenter.current().delegate = self
    nfcChannel = WalletNfcChannel(messenger: messenger)
    secureStorageChannel = SecureStorageChannel(messenger: messenger)
    addressBookChannel = AddressBookChannel(messenger: messenger)
    receiveAddressChannel = ReceiveAddressChannel(messenger: messenger)
  }
  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    guard let provider = pushProvider else {
      pushRegistration?(FlutterError(code: "PUSH_ENVIRONMENT", message: "Missing or invalid APNs signing environment", details: nil))
      pushRegistration = nil
      return
    }
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    let changed = apnsToken != token
    apnsToken = token
    pushRegistration?(["provider": provider, "token": token])
    NSLog("[WalletPush] APNs token registered provider=%@", provider)
    pushRegistration = nil
    if changed { pushChannel?.invokeMethod("tokenChanged", arguments: nil) }
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    pushRegistration?(FlutterError(code: "PUSH_TOKEN", message: "APNs registration failed", details: nil))
    pushRegistration = nil
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  override func userNotificationCenter(_ center: UNUserNotificationCenter,
      willPresent notification: UNNotification,
      withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .sound])
  }

}

private final class NativeProcessingOverlay {
  static let shared = NativeProcessingOverlay()
  private var view: UIView?

  func show() {
    DispatchQueue.main.async {
      guard self.view == nil,
            let window = UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene })
              .flatMap(\.windows)
              .first(where: { $0.isKeyWindow }) else { return }
      let overlay = UIView(frame: window.bounds)
      // Match the new wallet UI: a deep black full-screen mask keeps the
      // underlying NFC screen from competing with the processing state.
      overlay.backgroundColor = UIColor(red: 0.043, green: 0.043, blue: 0.043, alpha: 0.86)
      overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      let card = UIView()
      card.translatesAutoresizingMaskIntoConstraints = false
      card.backgroundColor = UIColor(red: 0.094, green: 0.094, blue: 0.094, alpha: 0.98)
      card.layer.cornerRadius = 18
      card.layer.borderWidth = 1
      card.layer.borderColor = UIColor(red: 0.161, green: 0.161, blue: 0.161, alpha: 1).cgColor
      overlay.addSubview(card)
      NSLayoutConstraint.activate([
        card.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
        card.centerYAnchor.constraint(equalTo: overlay.centerYAnchor, constant: -overlay.bounds.height * 0.175),
        card.widthAnchor.constraint(equalToConstant: 168),
        card.heightAnchor.constraint(equalToConstant: 168),
      ])
      let spinner = CAShapeLayer()
      spinner.frame = CGRect(x: 40, y: 40, width: 88, height: 88)
      spinner.path = UIBezierPath(
        arcCenter: CGPoint(x: 44, y: 44),
        radius: 39,
        startAngle: 0,
        endAngle: .pi * 1.7,
        clockwise: true
      ).cgPath
      spinner.fillColor = UIColor.clear.cgColor
      // Use the primary UI text tone so the indicator remains legible over
      // the intentionally dark processing mask.
      spinner.strokeColor = UIColor(red: 0.961, green: 0.961, blue: 0.961, alpha: 1).cgColor
      spinner.lineWidth = 4.5
      spinner.lineCap = .round
      card.layer.addSublayer(spinner)
      let rotation = CABasicAnimation(keyPath: "transform.rotation")
      rotation.toValue = Double.pi * 2
      rotation.duration = 0.9
      rotation.repeatCount = .infinity
      rotation.timingFunction = CAMediaTimingFunction(name: .linear)
      spinner.add(rotation, forKey: "nativeProcessingRotation")
      window.addSubview(overlay)
      self.view = overlay
    }
  }

  func hide() {
    DispatchQueue.main.async {
      self.view?.removeFromSuperview()
      self.view = nil
    }
  }
}

private final class WalletNfcChannel: NSObject, NFCTagReaderSessionDelegate {
  private static let channelName = "com.huaxin.wallet.qwold/nfc"
  private var channel: FlutterMethodChannel!
  private var session: NFCTagReaderSession?
  private var tag: NFCISO7816Tag?
  private var pendingStart: FlutterResult?
  private var timeoutTimer: Timer?
  private var progressTimer: Timer?
  private var progressStep = 0
  private var stoppedExplicitly = false
  private var sessionStartedAt: Date?
  private var firstApduAt: Date?
  private var sessionLocale: String?
  private var invalidationRequests: [ObjectIdentifier: Date] = [:]

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "showProcessingOverlay":
      NativeProcessingOverlay.shared.show()
      result(nil)
    case "hideProcessingOverlay":
      NativeProcessingOverlay.shared.hide()
      result(nil)
    case "isAvailable", "isEnabled":
      result(NFCNDEFReaderSession.readingAvailable)
    case "startSession":
      startSession(call, result: result)
    case "transceive":
      transceive(call.arguments, result: result)
    case "stopSession":
      stopProgress()
      stoppedExplicitly = true
      finishPending(code: "NFC_CANCELLED", message: "NFC session was cancelled.")
      if let activeSession = session {
        let arguments = call.arguments as? [String: Any]
        let successful = arguments?["successful"] as? Bool ?? false
        let successMessage = arguments?["successMessage"] as? String
        let failureReason = arguments?["failureReason"] as? String
        let requestedAt = Date()
        invalidationRequests[ObjectIdentifier(activeSession)] = requestedAt
        let sessionElapsed = sessionStartedAt.map { requestedAt.timeIntervalSince($0) * 1_000 } ?? 0
        NSLog("[NfcPerf] invalidation requested sessionElapsedMs=%.1f", sessionElapsed)
        if let failureReason {
          let messageKey: String
          switch failureReason {
          case "duplicateCard": messageKey = "nfc_duplicate_card"
          case "wrongStep": messageKey = "nfc_wrong_step"
          case "wrongWallet": messageKey = "nfc_wrong_wallet"
          case "walletCardRequired": messageKey = "nfc_wallet_card_required"
          case "blankCardRequired": messageKey = "nfc_blank_card_required"
          case "pinIncorrect": messageKey = "nfc_pin_incorrect"
          case "pinBlocked": messageKey = "nfc_pin_blocked"
          case "unsupportedCard": messageKey = "nfc_scan_unsupported"
          case "abnormalCard": messageKey = "nfc_abnormal_card"
          case "communicationFailed": messageKey = "nfc_communication_failed"
          default: messageKey = "nfc_operation_failed"
          }
          activeSession.invalidate(errorMessage: localizedMessage(messageKey))
        } else if successful {
          let messageKey = successMessage == "read" ? "nfc_read_success" : "nfc_write_success"
          activeSession.alertMessage = localizedMessage(messageKey)
          activeSession.invalidate()
        } else if tag != nil {
          activeSession.invalidate(errorMessage: localizedMessage("nfc_operation_failed"))
        } else {
          activeSession.invalidate()
        }
      }
      clearSession()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startSession(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard NFCNDEFReaderSession.readingAvailable else {
      result(FlutterError(code: "NFC_UNAVAILABLE", message: "This device does not support NFC.", details: nil))
      return
    }
    guard session == nil, pendingStart == nil else {
      result(FlutterError(code: "NFC_SESSION_ACTIVE", message: "An NFC session is already active.", details: nil))
      return
    }

    let arguments = call.arguments as? [String: Any]
    let requestedTimeout = (arguments?["timeoutMs"] as? NSNumber)?.doubleValue ?? 30_000
    let timeout = min(max(requestedTimeout, 1_000), 120_000) / 1_000
    guard let readerSession = NFCTagReaderSession(
      pollingOption: .iso14443,
      delegate: self,
      queue: nil
    ) else {
      result(FlutterError(code: "NFC_UNAVAILABLE", message: "Unable to start an NFC session.", details: nil))
      return
    }
    pendingStart = result
    stoppedExplicitly = false
    sessionStartedAt = Date()
    firstApduAt = nil
    sessionLocale = (arguments?["locale"] as? String) ?? Locale.current.identifier
    readerSession.alertMessage = localizedMessage("nfc_scan_prompt")
    session = readerSession
    readerSession.begin()
    timeoutTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self, weak readerSession] _ in
      guard let self, let readerSession, self.session === readerSession else { return }
      self.finishPending(code: "NFC_TIMEOUT", message: "No ISO-DEP card was detected before timeout.")
      readerSession.invalidate(errorMessage: self.localizedMessage("nfc_scan_timeout"))
      self.clearSession()
    }
  }

  func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

  func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
    guard pendingStart != nil else { return }
    DispatchQueue.main.async {
      let feedback = UIImpactFeedbackGenerator(style: .heavy)
      feedback.prepare()
      feedback.impactOccurred(intensity: 1.0)
      AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
    guard tags.count == 1 else {
      session.alertMessage = localizedMessage("nfc_scan_one_card")
      session.restartPolling()
      return
    }
    guard case let .iso7816(discoveredTag) = tags[0] else {
      finishPending(code: "NFC_UNSUPPORTED_TAG", message: "The detected tag is not ISO-DEP.")
      session.invalidate(errorMessage: localizedMessage("nfc_scan_unsupported"))
      clearSession()
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.session === session else { return }
      self.startProgress(for: session)
    }
    session.connect(to: tags[0]) { [weak self] error in
      DispatchQueue.main.async {
        guard let self else { return }
        guard self.session === session else { return }
        if let error {
          self.finishPending(code: "NFC_CONNECT_FAILED", message: error.localizedDescription)
          session.invalidate(errorMessage: self.localizedMessage("nfc_scan_failed"))
          self.clearSession()
          return
        }
        self.tag = discoveredTag
        self.timeoutTimer?.invalidate()
        self.timeoutTimer = nil
        let identifier = discoveredTag.identifier.map { String(format: "%02X", $0) }.joined()
        let callback = self.pendingStart
        self.pendingStart = nil
        callback?([
          "identifier": identifier,
          "maxTransceiveLength": 65_535,
          "extendedLengthSupported": true,
        ])
      }
    }
  }

  func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      if let requestedAt = self.invalidationRequests.removeValue(forKey: ObjectIdentifier(session)) {
        NSLog(
          "[NfcPerf] invalidation completed elapsedMs=%.1f error=%@",
          Date().timeIntervalSince(requestedAt) * 1_000,
          error.localizedDescription
        )
      }
      guard self.session === session else { return }
      if self.pendingStart != nil && !self.stoppedExplicitly {
        let readerError = error as? NFCReaderError
        let timedOut = readerError?.code == .readerSessionInvalidationErrorSessionTimeout
        self.finishPending(
          code: timedOut ? "NFC_TIMEOUT" : "NFC_CANCELLED",
          message: timedOut ? "No ISO-DEP card was detected before timeout." : "NFC session was cancelled."
        )
      }
      self.clearSession()
    }
  }

  private func transceive(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let data = arguments as? FlutterStandardTypedData, !data.data.isEmpty else {
      result(FlutterError(code: "NFC_INVALID_APDU", message: "APDU command is empty.", details: nil))
      return
    }
    guard let tag, let session, session.isReady else {
      result(FlutterError(code: "NFC_NO_SESSION", message: "No connected ISO-DEP card session.", details: nil))
      return
    }
    guard let command = NFCISO7816APDU(data: data.data) else {
      result(FlutterError(code: "NFC_INVALID_APDU", message: "APDU command is invalid.", details: nil))
      return
    }
    let sentAt = Date()
    if firstApduAt == nil {
      firstApduAt = sentAt
    }
    let instructionByte = data.data.count > 1 ? data.data[1] : nil
    let instruction = instructionByte.map { String(format: "%02X", $0) } ?? "??"
    let sessionElapsed = sessionStartedAt.map { sentAt.timeIntervalSince($0) * 1_000 } ?? 0
    let flowElapsed = firstApduAt.map { sentAt.timeIntervalSince($0) * 1_000 } ?? 0
    NSLog(
      "WalletNfc transceive ins=%@ length=%d elapsedMs=%.0f sinceFirstMs=%.0f",
      instruction,
      data.data.count,
      sessionElapsed,
      flowElapsed
    )
    tag.sendCommand(apdu: command) { response, sw1, sw2, error in
      DispatchQueue.main.async {
        if let error {
          NSLog("WalletNfc transceive failed ins=%@ error=%@", instruction, error.localizedDescription)
          if self.session === session {
            session.invalidate(errorMessage: self.localizedMessage("nfc_scan_failed"))
            self.clearSession()
          }
          result(FlutterError(
            code: "NFC_TRANSCEIVE_FAILED",
            message: error.localizedDescription,
            details: ["instruction": instruction]
          ))
          return
        }
        var completeResponse = response
        completeResponse.append(sw1)
        completeResponse.append(sw2)
        let elapsed = self.sessionStartedAt.map { Date().timeIntervalSince($0) * 1_000 } ?? 0
        NSLog(
          "WalletNfc response ins=%@ sw=%02X%02X responseBytes=%d elapsedMs=%.0f",
          instruction,
          sw1,
          sw2,
          response.count,
          elapsed
        )
        result(FlutterStandardTypedData(bytes: completeResponse))
      }
    }
  }

  private func finishPending(code: String, message: String) {
    timeoutTimer?.invalidate()
    timeoutTimer = nil
    let callback = pendingStart
    pendingStart = nil
    callback?(FlutterError(code: code, message: message, details: nil))
  }

  private func clearSession() {
    stopProgress()
    timeoutTimer?.invalidate()
    timeoutTimer = nil
    tag = nil
    session = nil
    sessionStartedAt = nil
    firstApduAt = nil
    sessionLocale = nil
  }

  private func startProgress(for activeSession: NFCTagReaderSession) {
    stopProgress()
    let message = localizedMessage("nfc_card_detected_writing")
    let dotFrames = ["...", "..", ".", ".."]
    activeSession.alertMessage = message + dotFrames[progressStep]
    progressTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self, weak activeSession] _ in
      guard let self, let activeSession, self.session === activeSession else {
        self?.stopProgress()
        return
      }
      self.progressStep = (self.progressStep + 1) % dotFrames.count
      activeSession.alertMessage = message + dotFrames[self.progressStep]
    }
  }

  private func stopProgress() {
    progressTimer?.invalidate()
    progressTimer = nil
    progressStep = 0
  }

  private func localizedMessage(_ key: String) -> String {
    nfcLocalizedString(key, locale: sessionLocale ?? Locale.current.identifier)
  }
}

private func nfcLocalizedString(_ key: String, locale: String) -> String {
  let fallback: [String: String] = [
    "nfc_scan_prompt": "Place the wallet card against the top of the back of your iPhone.",
    "nfc_scan_timeout": "No wallet card was detected before the scan timed out.",
    "nfc_scan_one_card": "Present only one wallet card.",
    "nfc_scan_unsupported": "This NFC card is not supported.",
    "nfc_scan_failed": "Scan failed",
    "nfc_card_detected_writing": "Card detected. Keep it still while reading and writing",
    "nfc_write_success": "Card operation completed successfully.",
    "nfc_read_success": "Offline signing successful.",
    "nfc_duplicate_card": "Card already used.",
    "nfc_wrong_step": "Use the requested card.",
    "nfc_wrong_wallet": "This card does not belong to the current wallet. Please use a card from this wallet and try again.",
    "nfc_wallet_card_required": "Use a wallet card.",
    "nfc_blank_card_required": "Use a blank card.",
    "nfc_pin_incorrect": "Incorrect card password.",
    "nfc_pin_blocked": "Card is locked.",
    "nfc_abnormal_card": "Invalid wallet card.",
    "nfc_communication_failed": "Card connection lost.",
    "nfc_operation_failed": "Card operation failed.",
  ]
  guard let bundlePath = localizedBundlePath(locale: locale),
        let languageBundle = Bundle(path: bundlePath) else {
    return fallback[key] ?? "NFC operation failed."
  }
  return languageBundle.localizedString(
    forKey: key,
    value: fallback[key] ?? "NFC operation failed.",
    table: "Nfc"
  )
}

private func localizedBundlePath(locale: String) -> String? {
  let parsedLocale = Locale(identifier: locale)
  let language = parsedLocale.languageCode ?? "en"
  let script = parsedLocale.scriptCode ?? ""
  let region = parsedLocale.regionCode?.uppercased() ?? ""
  let localization: String
  if language == "zh" && (script == "Hant" || ["TW", "HK", "MO"].contains(region)) {
    localization = "zh-Hant"
  } else if language == "zh" {
    localization = "zh-Hans"
  } else if language == "en" {
    localization = "en"
  } else {
    localization = "en"
  }
  return Bundle.main.path(forResource: localization, ofType: "lproj")
}

private final class SecureStorageChannel {
  private static let channelName = "com.huaxin.wallet.qwold/secure_storage"
  private static let service = "com.huaxin.wallet.qwold.secure-store-v1"
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: FlutterResult) {
    guard let arguments = call.arguments as? [String: Any],
          let key = arguments["key"] as? String,
          key.range(of: "^[A-Za-z0-9:._-]{1,160}$", options: .regularExpression) != nil
    else {
      result(FlutterError(code: "SECURE_STORAGE_INVALID_KEY", message: "Invalid secure storage key.", details: nil))
      return
    }

    switch call.method {
    case "write":
      guard let value = arguments["value"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "SECURE_STORAGE_INVALID_VALUE", message: "Value is missing.", details: nil))
        return
      }
      let status = write(key: key, value: value.data)
      complete(status: status, success: nil, result: result)
    case "read":
      var item: CFTypeRef?
      let status = SecItemCopyMatching(query(key: key, returningData: true) as CFDictionary, &item)
      if status == errSecItemNotFound {
        result(nil)
      } else if status == errSecSuccess, let data = item as? Data {
        result(FlutterStandardTypedData(bytes: data))
      } else {
        complete(status: status, success: nil, result: result)
      }
    case "delete":
      let status = SecItemDelete(query(key: key) as CFDictionary)
      complete(status: status == errSecItemNotFound ? errSecSuccess : status, success: nil, result: result)
    case "containsKey":
      let status = SecItemCopyMatching(query(key: key) as CFDictionary, nil)
      if status == errSecSuccess || status == errSecItemNotFound {
        result(status == errSecSuccess)
      } else {
        complete(status: status, success: false, result: result)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func query(key: String, returningData: Bool = false) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.service,
      kSecAttrAccount as String: key,
    ]
    if returningData {
      query[kSecReturnData as String] = true
      query[kSecMatchLimit as String] = kSecMatchLimitOne
    }
    return query
  }

  private func write(key: String, value: Data) -> OSStatus {
    let existing = SecItemCopyMatching(query(key: key) as CFDictionary, nil)
    if existing == errSecSuccess {
      return SecItemUpdate(
        query(key: key) as CFDictionary,
        [kSecValueData as String: value] as CFDictionary
      )
    }
    guard existing == errSecItemNotFound else { return existing }
    var attributes = query(key: key)
    attributes[kSecValueData as String] = value
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(attributes as CFDictionary, nil)
  }

  private func complete(status: OSStatus, success: Any?, result: FlutterResult) {
    if status == errSecSuccess {
      result(success)
      return
    }
    let message = SecCopyErrorMessageString(status, nil) as String? ?? "Secure storage failed."
    result(FlutterError(code: "SECURE_STORAGE_FAILURE", message: message, details: status))
  }
}


/// Installation-local address book. Keychain access is authorized by the same
/// LAContext that unlocks the app; no second Face ID prompt is necessary.
private final class AddressBookChannel {
  private static let service = "com.huaxin.wallet.qwold.address-book.v1"
  private let channel: FlutterMethodChannel
  private let directory: URL
  private let dataURL: URL
  private let aad = Data("qwold-address-book-v1".utf8)
  private var migrationAuthorized = false
  private var sessionKey: Data?
  private var context: LAContext?
  private var generation = 0
  private var authenticating = false
  private var storageReady = false

  private static var keyQuery: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service, kSecAttrAccount as String: "data-key"]
  }
  init(messenger: FlutterBinaryMessenger) {
    directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("address_book_v1", isDirectory: true)
    dataURL = directory.appendingPathComponent("entries")
    channel = FlutterMethodChannel(name: "com.huaxin.wallet.qwold/address_book", binaryMessenger: messenger)
    // The non-backed-up directory is the installation marker, not UserDefaults
    // (which can be restored). Remove surviving Keychain entries after reinstall.
    if !FileManager.default.fileExists(atPath: directory.path) {
      SecItemDelete(Self.keyQuery as CFDictionary)
      SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service + ".hmac.v2", kSecAttrAccount as String: "integrity-key"] as CFDictionary)
    }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      var url = directory
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
      storageReady = true
    } catch { /* Reads/writes report errors; never replace unreadable data. */ }
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result: result) }
  }
  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    do {
      if call.method != "authenticate" && call.method != "endSession" && !storageReady { throw VaultError.locked }
      switch call.method {
      case "authenticate":
        authenticate(args["reason"] as? String ?? "Authenticate", result: result)
      case "endSession":
        endSession()
        result(nil)
      case "clear":
        try save(encodeAuthenticated(Data("{\"version\":1,\"entries\":[]}".utf8)))
        let status = SecItemDelete(Self.keyQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.locked }
        endSession()
        result(nil)
      case "read":
        if let data = try readVerified() { result(FlutterStandardTypedData(bytes: data)) }
        else { result(nil) }
      case "write":
        guard let bytes = args["data"] as? FlutterStandardTypedData else { throw VaultError.invalid }
        _ = try readVerified()
        try save(encodeAuthenticated(bytes.data))
        result(nil)
      case "migrateLegacy":
        guard migrationAuthorized else { throw VaultError.locked }
        migrationAuthorized = false
        guard let old = try readFile(), old.first == 0, try macKey(create: false) == nil else { throw VaultError.invalid }
        try save(encodeAuthenticated(decode(old)))
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: (error as? VaultError) == .unsigned ? "ADDRESS_BOOK_LEGACY" : "ADDRESS_BOOK_STORAGE", message: "Address book could not be verified or saved.", details: nil))
    }
  }
  func endSession() {
    generation += 1
    migrationAuthorized = false
    context?.invalidate()
    context = nil
    sessionKey = nil
  }
  private enum VaultError: Error { case invalid, locked, unsigned }
  private func readFile() throws -> Data? {
    guard FileManager.default.fileExists(atPath: dataURL.path) else { return nil }
    let data = try Data(contentsOf: dataURL)
    guard !data.isEmpty else { throw VaultError.invalid }
    return data
  }
  private func save(_ data: Data) throws {
    try data.write(to: dataURL, options: [.atomic, .completeFileProtection])
  }
  private func macKey(create: Bool) throws -> Data? {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.service + ".hmac.v2", kSecAttrAccount as String: "integrity-key"]
    var lookup = query
    lookup[kSecReturnData as String] = true
    lookup[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(lookup as CFDictionary, &item)
    if status == errSecSuccess {
      guard let bytes = item as? Data, bytes.count == 32 else { throw VaultError.invalid }
      return bytes
    }
    guard status == errSecItemNotFound else { throw VaultError.locked }
    guard create else { return nil }
    var bytes = Data(count: 32)
    guard bytes.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }) == errSecSuccess else { throw VaultError.invalid }
    var attributes = query
    attributes[kSecValueData as String] = bytes
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw VaultError.locked }
    return bytes
  }
  private func authenticatedBytes(_ data: Data) -> Data { aad + Data([2]) + data }
  private func encodeAuthenticated(_ data: Data) throws -> Data {
    guard let key = try macKey(create: true) else { throw VaultError.locked }
    let tag = HMAC<SHA256>.authenticationCode(for: authenticatedBytes(data), using: SymmetricKey(data: key))
    return Data([2]) + Data(tag) + data
  }
  private func readVerified() throws -> Data? {
    guard let encoded = try readFile() else {
      guard try macKey(create: false) == nil else { throw VaultError.invalid }
      return nil
    }
    if encoded.first == 2 {
      guard encoded.count >= 33, let key = try macKey(create: false) else { throw VaultError.invalid }
      let data = Data(encoded.dropFirst(33))
      guard HMAC<SHA256>.isValidAuthenticationCode(encoded.dropFirst().prefix(32), authenticating: authenticatedBytes(data), using: SymmetricKey(data: key)) else { throw VaultError.invalid }
      return data
    }
    // Never accept an older format after integrity protection was provisioned.
    guard try macKey(create: false) == nil else { throw VaultError.invalid }
    guard encoded.first != 0 else { throw VaultError.unsigned }
    let data = try decode(encoded)
    try save(encodeAuthenticated(data))
    return data
  }
  private func decode(_ data: Data) throws -> Data {
    switch data.first {
    case 0: return Data(data.dropFirst())
    case 1:
      guard let key = sessionKey else { throw VaultError.locked }
      return try AES.GCM.open(AES.GCM.SealedBox(combined: data.dropFirst()), using: SymmetricKey(data: key), authenticating: aad)
    default: throw VaultError.invalid
    }
  }
  private func unlockKey(_ context: LAContext) throws -> Data {
    guard storageReady else { throw VaultError.locked }
    var query = Self.keyQuery
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    query[kSecUseAuthenticationContext as String] = context
    query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data, data.count == 32 { return data }
    throw VaultError.locked
  }
  private func authenticate(_ reason: String, result: @escaping FlutterResult) {
    guard !authenticating else { result(false); return }
    authenticating = true
    let current = generation
    let auth = LAContext()
    context = auth
    auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
      DispatchQueue.main.async {
        guard let self else { result(false); return }
        self.authenticating = false
        guard success, current == self.generation else { result(false); return }
        // A corrupt/missing address-book key must not lock the user out of the
        // wallet. Only address-book operations fail closed in that situation.
        self.migrationAuthorized = true
        if (try? self.readFile()?.first) == 1 { self.sessionKey = try? self.unlockKey(auth) }
        result(true)
      }
    }
  }
}

/// Authentication-bound receive-address HMAC vault; independent of the app lock and wallet secrets.
private final class ReceiveAddressChannel {
  private static let service = "com.huaxin.wallet.qwold.receive-address.v1"
  private let channel: FlutterMethodChannel
  private let directory: URL
  private var authorizedUntil: TimeInterval = 0
  private var sessionKey: Data?
  private var context: LAContext?
  private var generation = 0
  private var authenticating = false
  private var storageReady = false

  private static var keyQuery: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service, kSecAttrAccount as String: "data-key"]
  }
  init(messenger: FlutterBinaryMessenger) {
    directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("receive_address_v1", isDirectory: true)
    channel = FlutterMethodChannel(name: "com.huaxin.wallet.qwold/receive_address", binaryMessenger: messenger)
    // The non-backed-up directory is the installation marker, not UserDefaults
    // (which can be restored). Remove surviving Keychain entries after reinstall.
    if !FileManager.default.fileExists(atPath: directory.path) {
      SecItemDelete(Self.keyQuery as CFDictionary)
    }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      var url = directory
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
      storageReady = true
    } catch { /* Reads/writes report errors; never replace unreadable data. */ }
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result: result) }
  }
  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    do {
      if call.method != "authenticate" && call.method != "endSession" && !storageReady { throw VaultError.locked }
      switch call.method {
      case "authenticate":
        authenticate(args["reason"] as? String ?? "Authenticate", result: result)
      case "endSession":
        endSession()
        result(nil)
      case "mac":
        guard let bytes = args["data"] as? FlutterStandardTypedData,
              bytes.data.count <= 2_000_000, ProcessInfo.processInfo.systemUptime < authorizedUntil, let key = sessionKey else { throw VaultError.locked }
        let code = HMAC<SHA256>.authenticationCode(for: bytes.data, using: SymmetricKey(data: key))
        result(FlutterStandardTypedData(bytes: Data(code)))
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "RECEIVE_ADDRESS_STORAGE", message: "Receive address could not be opened or saved.", details: nil))
    }
  }
  func deviceLocked() {
    endSession()
    channel.invokeMethod("deviceLocked", arguments: nil)
  }
  func endSession() {
    generation += 1
    authorizedUntil = 0
    context?.invalidate()
    context = nil
    sessionKey = nil
  }
  private enum VaultError: Error { case invalid, locked }
  private func unlockKey(_ context: LAContext) throws -> Data {
    guard storageReady else { throw VaultError.locked }
    var query = Self.keyQuery
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    query[kSecUseAuthenticationContext as String] = context
    query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data, data.count == 32 { return data }
    guard status == errSecItemNotFound else { throw VaultError.locked }
    var bytes = Data(count: 32)
    let randomStatus = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
    guard randomStatus == errSecSuccess else { throw VaultError.invalid }
    var error: Unmanaged<CFError>?
    guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, &error) else { throw VaultError.locked }
    var attributes = Self.keyQuery
    attributes[kSecValueData as String] = bytes
    attributes[kSecAttrAccessControl as String] = access
    guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw VaultError.locked }
    return bytes
  }
  private func authenticate(_ reason: String, result: @escaping FlutterResult) {
    guard !authenticating else { result(false); return }
    authenticating = true
    let current = generation
    let auth = LAContext()
    context = auth
    auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
      DispatchQueue.main.async {
        guard let self else { result(false); return }
        self.authenticating = false
        guard success, current == self.generation else { result(false); return }
        do {
          self.sessionKey = try self.unlockKey(auth)
          self.authorizedUntil = ProcessInfo.processInfo.systemUptime + 60
          result(true)
        } catch {
          self.sessionKey = nil
          result(FlutterError(code: "RECEIVE_ADDRESS_KEY", message: "Receive address key unavailable", details: nil))
        }
      }
    }
  }
}
