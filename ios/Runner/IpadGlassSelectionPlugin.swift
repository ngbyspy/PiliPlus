import Flutter
import UIKit

/// Original Flutter controls remain visible. UIKit renders one temporary lens,
/// with no permanent button backgrounds, labels, track, or custom shader.
final class IpadGlassSelectionPlugin: NSObject, FlutterPlugin {
  static let channelName = "com.ngbyspy.piliplus/ipad_glass_hold"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(IpadGlassSelectionPlugin(), channel: channel)
    registrar.register(IpadGlassSelectionFactory(messenger: registrar.messenger()),
                       withId: "\(channelName)/view")
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "isSupported" else { result(FlutterMethodNotImplemented); return }
    if #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad {
      result(true)
    } else {
      result(false)
    }
  }
}

private final class IpadGlassSelectionFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger; super.init() }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
    -> FlutterPlatformView {
    if #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad {
      return IpadGlassSelectionView(frame: frame, id: viewId, args: args, messenger: messenger)
    }
    return EmptyGlassSelectionView(frame: frame)
  }
}

private final class EmptyGlassSelectionView: NSObject, FlutterPlatformView {
  let host: UIView
  init(frame: CGRect) { host = UIView(frame: frame); super.init() }
  func view() -> UIView { host }
}

@available(iOS 26.0, *)
private final class IpadGlassSelectionView: NSObject, FlutterPlatformView {
  let host: IpadGlassSelectionHost
  let channel: FlutterMethodChannel
  init(frame: CGRect, id: Int64, args: Any?, messenger: FlutterBinaryMessenger) {
    host = IpadGlassSelectionHost(frame: frame)
    channel = FlutterMethodChannel(name: "\(IpadGlassSelectionPlugin.channelName)/\(id)",
                                   binaryMessenger: messenger)
    super.init()
    host.update(args as? [String: Any] ?? [:])
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else { result(FlutterMethodNotImplemented); return }
      guard let arguments = call.arguments as? [String: Any] else {
        result(FlutterError(code: "arguments", message: "Missing lens configuration", details: nil))
        return
      }
      self?.host.update(arguments)
      result(nil)
    }
  }
  deinit { channel.setMethodCallHandler(nil) }
  func view() -> UIView { host }
}

@available(iOS 26.0, *)
private final class IpadGlassSelectionHost: UIView {
  private let glass = UIGlassEffect(style: .clear)
  private let lens = UIVisualEffectView(effect: nil)

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    isUserInteractionEnabled = false
    isAccessibilityElement = false
    glass.isInteractive = true
    lens.isHidden = true
    lens.isUserInteractionEnabled = false
    lens.cornerConfiguration = .capsule()
    lens.clipsToBounds = true
    addSubview(lens)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  private func hideLens() {
    lens.layer.removeAllAnimations()
    lens.isHidden = true
    lens.effect = nil
    lens.transform = .identity
    lens.alpha = 1
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { hideLens() }
  }
  func update(_ arguments: [String: Any]) {
    guard arguments["active"] as? Bool == true,
          let values = arguments["rect"] as? [NSNumber], values.count == 4 else {
      hideLens()
      return
    }
    let numbers = values.map { CGFloat($0.doubleValue) }
    guard numbers.allSatisfy({ $0.isFinite }), numbers[2] > 0, numbers[3] > 0 else {
      hideLens()
      return
    }
    let rect = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    overrideUserInterfaceStyle = arguments["dark"] as? Bool == true ? .dark : .light
    let appearing = lens.isHidden
    lens.bounds = CGRect(origin: .zero, size: rect.size)
    lens.center = CGPoint(x: rect.midX, y: rect.midY)
    if appearing {
      lens.effect = glass
      lens.isHidden = false
      let reduceMotion = arguments["reduceMotion"] as? Bool == true || UIAccessibility.isReduceMotionEnabled
      if !reduceMotion {
        lens.alpha = 0
        lens.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        UIView.animate(withDuration: 0.16, delay: 0, usingSpringWithDamping: 0.8,
                       initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
          self.lens.alpha = 1
          self.lens.transform = .identity
        }
      }
    }
  }
}
