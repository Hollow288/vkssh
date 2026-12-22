import Cocoa
import FlutterMacOS
import Security

class MainFlutterWindow: NSWindow, NSDraggingDestination {
  private static let keychainService = "io.github.Hollow288.vkssh"
  private static let keychainAccount = "desk.local.v1"
  private var deviceChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerForDraggedTypes([.fileURL])

    let channel = FlutterMethodChannel(
      name: "dev.vkssh/device",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    deviceChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "window", message: "窗口已关闭", details: nil))
        return
      }
      switch call.method {
      case "storage":
        do {
          result(try self.loadStorage())
        } catch {
          result(FlutterError(code: "storage", message: error.localizedDescription, details: nil))
        }
      case "openDocument":
        self.pickPath(directories: false, result: result)
      case "openFolder":
        self.pickPath(directories: true, result: result)
      case "saveDocument":
        self.savePath(suggestedName: call.arguments as? String, result: result)
      case "startDragOut":
        result("unsupported")
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }

  private func dragCoordinates(_ sender: NSDraggingInfo) -> (Double, Double) {
    let pt = sender.draggingLocation
    let local = contentView?.convert(pt, from: nil) ?? pt
    let height = contentView?.bounds.height ?? frame.height
    let scale = Double(backingScaleFactor)
    return (Double(local.x) * scale, Double(height - local.y) * scale)
  }

  private func droppedFilePaths(_ sender: NSDraggingInfo) -> [String] {
    let urls = sender.draggingPasteboard.readObjects(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true]
    ) as? [URL] ?? []
    return urls.filter { $0.isFileURL }.map { $0.path }
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !droppedFilePaths(sender).isEmpty else { return [] }
    let (x, y) = dragCoordinates(sender)
    deviceChannel?.invokeMethod("externalDrag", arguments: ["phase": "over", "x": x, "y": y])
    return .copy
  }

  func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !droppedFilePaths(sender).isEmpty else { return [] }
    let (x, y) = dragCoordinates(sender)
    deviceChannel?.invokeMethod("externalDrag", arguments: ["phase": "over", "x": x, "y": y])
    return .copy
  }

  func draggingExited(_ sender: NSDraggingInfo?) {
    deviceChannel?.invokeMethod("externalDrag", arguments: ["phase": "leave", "x": 0.0, "y": 0.0])
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let paths = droppedFilePaths(sender)
    guard !paths.isEmpty else { return false }
    let (x, y) = dragCoordinates(sender)
    deviceChannel?.invokeMethod(
      "externalDrag",
      arguments: ["phase": "drop", "x": x, "y": y, "paths": paths]
    )
    return true
  }

  private func loadStorage() throws -> [String: String] {
    let fm = FileManager.default
    let appSupport = try fm.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let dir = appSupport.appendingPathComponent("vkssh", isDirectory: true)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)

    let key = try loadOrCreateKey(in: dir)
    return [
      "dir": dir.path,
      "home": fm.homeDirectoryForCurrentUser.path,
      "key": key.base64EncodedString(),
    ]
  }

  private func loadOrCreateKey(in dir: URL) throws -> Data {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: Self.keychainAccount,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data, data.count == 32 {
      return data
    }
    if status != errSecItemNotFound {
      throw NSError(
        domain: "vkssh.keychain",
        code: Int(status),
        userInfo: [NSLocalizedDescriptionKey: "无法读取 macOS 钥匙串 (\(status))"]
      )
    }
    let db = dir.appendingPathComponent("desk.sqlite")
    if FileManager.default.fileExists(atPath: db.path) {
      throw NSError(
        domain: "vkssh.keychain",
        code: -1,
        userInfo: [NSLocalizedDescriptionKey: "缺少本地密钥"]
      )
    }
    var raw = Data(count: 32)
    let randStatus = raw.withUnsafeMutableBytes { ptr -> OSStatus in
      guard let base = ptr.baseAddress else { return errSecAllocate }
      return SecRandomCopyBytes(kSecRandomDefault, 32, base)
    }
    guard randStatus == errSecSuccess else {
      throw NSError(
        domain: "vkssh.keychain",
        code: Int(randStatus),
        userInfo: [NSLocalizedDescriptionKey: "生成本地密钥失败 (\(randStatus))"]
      )
    }
    let addQuery: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: Self.keychainAccount,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      kSecValueData as String: raw,
    ]
    let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
    guard addStatus == errSecSuccess else {
      throw NSError(
        domain: "vkssh.keychain",
        code: Int(addStatus),
        userInfo: [NSLocalizedDescriptionKey: "保存密钥到 macOS 钥匙串失败 (\(addStatus))"]
      )
    }
    return raw
  }

  private func pickPath(directories: Bool, result: @escaping FlutterResult) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = !directories
    panel.canChooseDirectories = directories
    panel.allowsMultipleSelection = false
    panel.beginSheetModal(for: self) { response in
      if response == .OK, let url = panel.url {
        result(url.path)
      } else {
        result(nil)
      }
    }
  }

  private func savePath(suggestedName: String?, result: @escaping FlutterResult) {
    let panel = NSSavePanel()
    if let name = suggestedName, !name.isEmpty {
      panel.nameFieldStringValue = name
    }
    panel.beginSheetModal(for: self) { response in
      if response == .OK, let url = panel.url {
        result(url.path)
      } else {
        result(nil)
      }
    }
  }
}
