import Flutter
import UIKit

final class IpadGlassButtonsPlugin: NSObject, FlutterPlugin {
  static let channelName = "com.ngbyspy.piliplus/ipad_glass_buttons"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(IpadGlassButtonsPlugin(), channel: channel)
    registrar.register(IpadGlassButtonsFactory(messenger: registrar.messenger()),
                       withId: "\(channelName)/view")
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "isSupported" else {
      result(FlutterMethodNotImplemented)
      return
    }
    if #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad {
      result(true)
    } else {
      result(false)
    }
  }
}

private final class IpadGlassButtonsFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
    -> FlutterPlatformView {
    if #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad {
      return IpadGlassButtonsView(frame: frame, id: viewId, args: args, messenger: messenger)
    }
    return UnsupportedIpadGlassButtons(frame: frame)
  }
}

private final class UnsupportedIpadGlassButtons: NSObject, FlutterPlatformView {
  let host: UIView
  init(frame: CGRect) {
    host = UIView(frame: frame)
    super.init()
  }
  func view() -> UIView { host }
}

@available(iOS 26.0, *)
private final class IpadGlassButtonsView: NSObject, FlutterPlatformView {
  let host: IpadGlassButtonsHost
  let channel: FlutterMethodChannel

  init(frame: CGRect, id: Int64, args: Any?, messenger: FlutterBinaryMessenger) {
    host = IpadGlassButtonsHost(frame: frame)
    channel = FlutterMethodChannel(name: "\(IpadGlassButtonsPlugin.channelName)/\(id)",
                                   binaryMessenger: messenger)
    super.init()
    host.onAction = { [weak self] action, id in
      self?.channel.invokeMethod(action, arguments: ["id": id])
    }
    host.update(args as? [String: Any] ?? [:])
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else { result(FlutterMethodNotImplemented); return }
      guard let arguments = call.arguments as? [String: Any] else {
        result(FlutterError(code: "arguments", message: "Missing button configuration", details: nil))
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
private final class IpadGlassItemButton: UIButton {
  private let countLabel = UILabel()
  private var dotBadge = false

  func setBadge(_ value: String?) {
    countLabel.isHidden = value == nil
    dotBadge = value == "•" || value == ""
    countLabel.text = dotBadge ? nil : value
    countLabel.backgroundColor = .systemRed
    countLabel.textColor = .white
    countLabel.font = UIFont.systemFont(ofSize: 11, weight: .medium)
    countLabel.textAlignment = .center
    countLabel.isUserInteractionEnabled = false
    countLabel.isAccessibilityElement = false
    countLabel.layer.masksToBounds = true
    if countLabel.superview == nil { addSubview(countLabel) }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !countLabel.isHidden else { return }
    let height: CGFloat = dotBadge ? 8 : 18
    let width = dotBadge ? height : max(height, countLabel.sizeThatFits(bounds.size).width + 8)
    let imageFrame = imageView?.frame ?? CGRect(x: bounds.maxX - 8, y: 0, width: 0, height: 0)
    let centerX = min(bounds.maxX - width / 2, imageFrame.maxX)
    let centerY = max(height / 2, imageFrame.minY)
    countLabel.frame = CGRect(x: max(0, centerX - width / 2), y: centerY - height / 2,
                              width: width, height: height)
    countLabel.layer.cornerRadius = height / 2
    bringSubviewToFront(countLabel)
  }

  // Glass can have a small visible inset without shrinking the original tab
  // row's touch target. Adjacent hit regions meet at the six-point gap.
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: -3, dy: -4).contains(point)
  }
}

@available(iOS 26.0, *)
private final class IpadGlassButtonsHost: UIView {
  var onAction: ((String, String) -> Void)?
  private let scroll = UIScrollView()
  private var buttons: [String: IpadGlassItemButton] = [:]
  private var menuGestures: [String: [UIGestureRecognizer]] = [:]
  private var entries: [[String: Any]] = []
  private var selectedId = ""
  private var vertical = false
  private var scrollable = false
  private var centered = false
  private var hideLabels = false
  private var stackedSymbols = false
  private var fontSize: CGFloat = 14
  private var insets = UIEdgeInsets.zero
  private var revealSelection = true
  private var lastSize = CGSize.zero

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    scroll.backgroundColor = .clear
    scroll.showsHorizontalScrollIndicator = false
    scroll.showsVerticalScrollIndicator = false
    scroll.contentInsetAdjustmentBehavior = .never
    addSubview(scroll)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  private func color(_ value: Any?, fallback: UIColor) -> UIColor {
    guard let number = value as? NSNumber else { return fallback }
    let bits = number.uint32Value
    return UIColor(red: CGFloat((bits >> 16) & 255) / 255,
                   green: CGFloat((bits >> 8) & 255) / 255,
                   blue: CGFloat(bits & 255) / 255,
                   alpha: CGFloat((bits >> 24) & 255) / 255)
  }

  func update(_ arguments: [String: Any]) {
    let next = arguments["items"] as? [[String: Any]] ?? []
    let ids = next.compactMap { $0["id"] as? String }
    let nextSelected = arguments["selectedId"] as? String ?? ""
    if nextSelected != selectedId || ids != entries.compactMap({ $0["id"] as? String }) {
      revealSelection = true
    }
    selectedId = nextSelected
    entries = next
    vertical = arguments["vertical"] as? Bool ?? false
    scrollable = arguments["scrollable"] as? Bool ?? false
    centered = arguments["centered"] as? Bool ?? false
    hideLabels = arguments["hideLabels"] as? Bool ?? false
    stackedSymbols = arguments["stackedSymbols"] as? Bool ?? false
    fontSize = CGFloat((arguments["fontSize"] as? NSNumber)?.doubleValue ?? 14)
    fontSize = fontSize.isFinite ? min(60, max(10, fontSize)) : 14
    if let padding = arguments["padding"] as? [NSNumber], padding.count == 4 {
      insets = UIEdgeInsets(top: CGFloat(padding[1].doubleValue),
                           left: CGFloat(padding[0].doubleValue),
                           bottom: CGFloat(padding[3].doubleValue),
                           right: CGFloat(padding[2].doubleValue))
    }
    overrideUserInterfaceStyle = (arguments["dark"] as? Bool ?? false) ? .dark : .light
    let rtl = arguments["rtl"] as? Bool ?? false
    semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
    scroll.semanticContentAttribute = semanticContentAttribute
    let tint = color(arguments["tint"], fallback: .systemBlue)
    let foreground = color(arguments["foreground"], fallback: .label)
    let selectedForeground = color(arguments["selectedForeground"], fallback: .white)
    for id in Array(buttons.keys) where !ids.contains(id) {
      buttons.removeValue(forKey: id)?.removeFromSuperview()
      menuGestures.removeValue(forKey: id)
    }
    for entry in entries {
      guard let id = entry["id"] as? String else { continue }
      let button: IpadGlassItemButton
      if let existing = buttons[id] {
        button = existing
      } else {
        button = IpadGlassItemButton(type: .system)
        button.accessibilityIdentifier = id
        button.addTarget(self, action: #selector(IpadGlassButtonsHost.selected(_:)), for: .touchUpInside)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(menu(_:)))
        button.addGestureRecognizer(longPress)
        let secondary = UITapGestureRecognizer(target: self, action: #selector(secondaryMenu(_:)))
        secondary.buttonMaskRequired = .secondary
        button.addGestureRecognizer(secondary)
        menuGestures[id] = [longPress, secondary]
        buttons[id] = button
        scroll.addSubview(button)
      }
      let selected = id == selectedId
      // UIKit owns the entire material and interaction; no custom glass plate.
      var configuration = selected ? UIButton.Configuration.prominentGlass() : .glass()
      let label = entry["label"] as? String ?? ""
      let badge = entry["badge"] as? String
      configuration.title = hideLabels ? nil : label
      if let symbol = entry["symbol"] as? String, !symbol.isEmpty {
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 21)
      }
      configuration.imagePlacement = stackedSymbols ? .top : .leading
      configuration.imagePadding = 4
      configuration.buttonSize = .small
      configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
      configuration.baseBackgroundColor = selected ? tint : nil
      configuration.baseForegroundColor = selected ? selectedForeground : foreground
      let font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
      configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
        var attributes = attributes
        attributes.font = font
        return attributes
      }
      button.configuration = configuration
      button.isSelected = selected
      button.setBadge(badge)
      button.accessibilityLabel = label
      button.accessibilityValue = badge
      button.accessibilityTraits = selected ? [.button, .selected] : .button
      let hasMenu = entry["hasMenu"] as? Bool ?? false
      menuGestures[id]?.forEach { $0.isEnabled = hasMenu }
    }
    scroll.isScrollEnabled = scrollable || vertical
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if lastSize != bounds.size { revealSelection = true; lastSize = bounds.size }
    scroll.frame = bounds
    guard bounds.width > 0, bounds.height > 0, !entries.isEmpty else { return }
    let ordered = entries.compactMap { ($0["id"] as? String).flatMap { buttons[$0] } }
    let gap: CGFloat = 6
    let usableWidth = max(0, bounds.width - insets.left - insets.right - 8)
    if vertical {
      let rowHeight = max(stackedSymbols && !hideLabels ? 64 : 52, fontSize + 24)
      let total = CGFloat(ordered.count) * rowHeight + CGFloat(max(0, ordered.count - 1)) * gap
      var y = max(insets.top + 4, centered ? (bounds.height - total) / 2 : insets.top + 4)
      for button in ordered {
        button.frame = CGRect(x: insets.left + 4, y: y, width: usableWidth, height: rowHeight)
        y += rowHeight + gap
      }
      scroll.contentSize = CGSize(width: bounds.width, height: max(bounds.height, y + insets.bottom))
    } else {
      let height = max(0, bounds.height - insets.top - insets.bottom - 8)
      let equal = max(0, (usableWidth - CGFloat(max(0, ordered.count - 1)) * gap) / CGFloat(ordered.count))
      let widths = ordered.map { button -> CGFloat in
        scrollable ? max(44, button.sizeThatFits(CGSize(width: .greatestFiniteMagnitude, height: height)).width) : equal
      }
      let total = widths.reduce(0, +) + CGFloat(max(0, ordered.count - 1)) * gap
      var x = insets.left + 4 + (centered && total < usableWidth ? (usableWidth - total) / 2 : 0)
      for (index, button) in ordered.enumerated() {
        let position = effectiveUserInterfaceLayoutDirection == .rightToLeft
          ? max(bounds.width, total + insets.left + insets.right + 8) - x - widths[index] : x
        button.frame = CGRect(x: position, y: insets.top + 4, width: widths[index], height: height)
        x += widths[index] + gap
      }
      scroll.contentSize = CGSize(width: max(bounds.width, total + insets.left + insets.right + 8), height: bounds.height)
    }
    if revealSelection, !scroll.isDragging, !scroll.isDecelerating,
       let button = buttons[selectedId] {
      scroll.scrollRectToVisible(button.frame.insetBy(dx: -4, dy: -4), animated: false)
      revealSelection = false
    }
  }

  @objc private func selected(_ button: UIButton) {
    guard let id = button.accessibilityIdentifier else { return }
    onAction?("selected", id) // Repeated taps are meaningful to Flutter.
  }
  @objc private func menu(_ gesture: UILongPressGestureRecognizer) {
    if gesture.state == .began, let id = gesture.view?.accessibilityIdentifier {
      onAction?("menu", id)
    }
  }
  @objc private func secondaryMenu(_ gesture: UITapGestureRecognizer) {
    if gesture.state == .ended, let id = gesture.view?.accessibilityIdentifier {
      onAction?("menu", id)
    }
  }
}
