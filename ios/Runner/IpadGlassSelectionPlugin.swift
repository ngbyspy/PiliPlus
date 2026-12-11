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
      guard call.method == "update" || call.method == "finish" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self = self else { result(false); return }
      guard let arguments = call.arguments as? [String: Any] else {
        result(FlutterError(code: "arguments", message: "Missing lens configuration", details: nil))
        return
      }
      if call.method == "finish" {
        self.host.finish(arguments) { completed in result(completed) }
      } else {
        self.host.update(arguments)
        result(nil)
      }
    }
  }
  deinit { channel.setMethodCallHandler(nil) }
  func view() -> UIView { host }
}

@available(iOS 26.0, *)
private final class IpadGlassSelectionHost: UIView {
  private let glass = UIGlassEffect(style: .clear)
  private let lens = UIVisualEffectView(effect: nil)
  private var targetRect: CGRect?
  private var animationGeneration = 0
  private var finishReply: ((Bool) -> Void)?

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
    animationGeneration += 1
    let reply = finishReply
    finishReply = nil
    targetRect = nil
    lens.layer.removeAllAnimations()
    UIView.performWithoutAnimation {
      self.lens.isHidden = true
      self.lens.effect = nil
      self.lens.transform = .identity
    }
    reply?(false)
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { hideLens() }
  }
  private func rect(in arguments: [String: Any]) -> CGRect? {
    guard let values = arguments["rect"] as? [NSNumber], values.count == 4 else { return nil }
    let numbers = values.map { CGFloat($0.doubleValue) }
    guard numbers.allSatisfy({ $0.isFinite }), numbers[2] > 0, numbers[3] > 0 else {
      return nil
    }
    return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
  }

  private func reduceMotion(in arguments: [String: Any]) -> Bool {
    arguments["reduceMotion"] as? Bool == true || UIAccessibility.isReduceMotionEnabled
  }

  private func placeLens(_ rect: CGRect) {
    lens.bounds = CGRect(origin: .zero, size: rect.size)
    lens.center = CGPoint(x: rect.midX, y: rect.midY)
  }

  func update(_ arguments: [String: Any]) {
    guard arguments["active"] as? Bool == true, let rect = rect(in: arguments) else {
      hideLens()
      return
    }
    if finishReply != nil { hideLens() }
    overrideUserInterfaceStyle = arguments["dark"] as? Bool == true ? .dark : .light
    let appearing = lens.isHidden
    let moved = targetRect != rect
    targetRect = rect
    if reduceMotion(in: arguments) {
      lens.layer.removeAllAnimations()
      UIView.performWithoutAnimation {
        self.placeLens(rect)
        self.lens.transform = .identity
        self.lens.effect = self.glass
        self.lens.isHidden = false
      }
      return
    }
    if appearing {
      // Materialize the actual UIKit effect. The system spring drives the
      // scale; alpha stays at 1 so backdrop composition remains correct.
      placeLens(rect)
      lens.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
      lens.isHidden = false
      UIView.animate(springDuration: 0.32, bounce: 0.26,
                     options: [.beginFromCurrentState, .allowUserInteraction]) {
        self.lens.effect = self.glass
        self.lens.transform = .identity
      }
    } else if moved {
      // Retarget UIKit's running spring, preserving its current presentation
      // and velocity. No CADisplayLink or custom spring/velocity integrator.
      UIView.animate(springDuration: 0.20, bounce: 0.18,
                     options: [.beginFromCurrentState, .allowUserInteraction]) {
        self.placeLens(rect)
        self.lens.transform = .identity
      }
    }
  }

  func finish(_ arguments: [String: Any], completion: @escaping (Bool) -> Void) {
    guard let rect = rect(in: arguments), finishReply == nil else {
      hideLens()
      completion(false)
      return
    }
    // A release can arrive between the hold deadline and its first paint.
    // There is then no visible lens to animate, but the selection is valid.
    if lens.isHidden {
      completion(true)
      return
    }
    overrideUserInterfaceStyle = arguments["dark"] as? Bool == true ? .dark : .light
    animationGeneration += 1
    let generation = animationGeneration
    finishReply = completion
    if reduceMotion(in: arguments) {
      completeRelease(generation, completed: true)
      return
    }
    // Settle at the released option while UIKit dematerializes the glass.
    // Report completion only after it is hidden; Flutter can then switch pages.
    UIView.animate(springDuration: 0.24, bounce: 0.18,
                   options: [.beginFromCurrentState, .allowUserInteraction], animations: {
      self.placeLens(rect)
      self.lens.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
      self.lens.effect = nil
    }, completion: { [weak self] completed in
      self?.completeRelease(generation, completed: completed)
    })
  }

  private func completeRelease(_ generation: Int, completed: Bool) {
    guard generation == animationGeneration else { return }
    let reply = finishReply
    finishReply = nil
    hideLens()
    reply?(completed)
  }
}
