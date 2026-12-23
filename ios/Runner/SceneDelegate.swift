import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var launchOverlay: UIView?
  private var launchCheckTimer: Timer?
  // The launch branding is only needed during the initial Flutter startup.
  // sceneDidBecomeActive is also called after an NFC reader session closes;
  // do not recreate the overlay during that lifecycle transition.
  private var launchOverlayInstalled = false

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    installLaunchOverlay()
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    // Loss of focus also occurs for Core NFC and other foreground system UI.
    // Cover only on background entry, before iOS captures the app snapshot.
    AppLockPrivacy.show(in: window)
    super.sceneDidEnterBackground(scene)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    installLaunchOverlay()
  }

  private func installLaunchOverlay() {
    guard !launchOverlayInstalled, launchOverlay == nil, let window else { return }
    launchOverlayInstalled = true

    let overlay = UIView(frame: window.bounds)
    overlay.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 11 / 255, alpha: 1)
    overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    let imageView = UIImageView(image: UIImage(named: "BastionLaunchBranding"))
    imageView.contentMode = .center
    imageView.translatesAutoresizingMaskIntoConstraints = false
    overlay.addSubview(imageView)
    NSLayoutConstraint.activate([
      imageView.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
      imageView.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
      imageView.widthAnchor.constraint(equalToConstant: 300),
      imageView.heightAnchor.constraint(equalToConstant: 220),
    ])
    window.addSubview(overlay)
    launchOverlay = overlay
    launchCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
      guard let self,
            let flutterViewController = self.window?.rootViewController as? FlutterViewController else { return }
      guard flutterViewController.isDisplayingFlutterUI else { return }
      self.launchCheckTimer?.invalidate()
      self.launchCheckTimer = nil
      self.launchOverlay?.removeFromSuperview()
      self.launchOverlay = nil
    }
  }

  deinit {
    launchCheckTimer?.invalidate()
  }
}

// Native cover is installed before iOS takes the app-switcher snapshot. Flutter
// removes it only after its locked/unlocked surface has rendered on resume.
enum AppLockPrivacy {
  static var enabled = false
  private static var cover: UIView?

  static func show(in window: UIWindow?) {
    guard enabled, cover == nil, let window else { return }
    let view = UIView(frame: window.bounds)
    view.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 11 / 255, alpha: 1)
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    let label = UILabel()
    label.text = "Qwold"
    label.textColor = .lightGray
    label.font = .systemFont(ofSize: 16, weight: .medium)
    label.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
    window.addSubview(view)
    cover = view
  }

  static func hide() {
    cover?.removeFromSuperview()
    cover = nil
  }
}
