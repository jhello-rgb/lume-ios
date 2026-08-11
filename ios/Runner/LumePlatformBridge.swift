import CoreImage
import CoreLocation
import CryptoKit
import Flutter
import Photos
import UIKit
import Vision

/// Native iPhone features used by the Flutter gallery. Everything stays on the
/// device except the network services explicitly used by Flutter (map/share).
final class LumePlatformBridge: NSObject {
  private static var shared: LumePlatformBridge?
  private let imageManager = PHCachingImageManager()
  private let resourceManager = PHAssetResourceManager.default()
  private let ciContext = CIContext(options: [.cacheIntermediates: false])
  private var privacyOverlay: UIView?
  private var secureContentEnabled = false

  static func register(with messenger: FlutterBinaryMessenger) {
    let bridge = LumePlatformBridge()
    shared = bridge
    let channel = FlutterMethodChannel(
      name: "fr.lume.gallery/actions",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak bridge] call, result in
      bridge?.handle(call, result: result)
    }
  }

  override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(applicationWillResignActive),
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(applicationDidBecomeActive),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "shareImages":
      shareAssets(ids: arguments["ids"] as? [String] ?? [], result: result)
    case "shareMedia":
      let items = arguments["items"] as? [[String: Any]] ?? []
      shareAssets(ids: items.compactMap { $0["id"] as? String }, result: result)
    case "shareText":
      shareText(arguments["text"] as? String, result: result)
    case "openMedia":
      result(nil)
    case "updateImageDates":
      updateImageDates(arguments["updates"] as? [[String: Any]] ?? [], result: result)
    case "importPrivateImages":
      importPrivateImages(arguments["ids"] as? [String] ?? [], result: result)
    case "restorePrivateImage":
      restorePrivateImage(arguments, result: result)
    case "setSecureWindow":
      secureContentEnabled = arguments["enabled"] as? Bool ?? false
      if !secureContentEnabled { removePrivacyOverlay() }
      result(nil)
    case "getImageTakenDates":
      getImageTakenDates(result: result)
    case "getPhotoInsights":
      getPhotoInsights(arguments["items"] as? [[String: Any]] ?? [], result: result)
    case "getSmartAnalysisCapabilities":
      result([
        "locationAllowed": true,
        "faceEngine": "Apple Vision",
        "analysisVersion": 4,
      ])
    case "clearPhotoInsights":
      clearPhotoInsights(result: result)
    case "resolvePlace":
      resolvePlace(arguments, result: result)
    case "getThumbnailCacheDirectory":
      result(thumbnailCacheDirectory().path)
    case "scheduleBackgroundPreparation":
      // iOS decides when background work may run. Flutter resumes safely the
      // next time Lume becomes active instead of keeping a task alive by force.
      result(false)
    case "saveSharedMedia":
      saveSharedMedia(arguments, result: result)
    case "editImage":
      editImage(arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  @objc private func applicationWillResignActive() {
    if secureContentEnabled { installPrivacyOverlay() }
  }

  @objc private func applicationDidBecomeActive() {
    removePrivacyOverlay()
  }

  private func installPrivacyOverlay() {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.privacyOverlay == nil, let window = Self.keyWindow else { return }
      let overlay = UIView(frame: window.bounds)
      overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      overlay.backgroundColor = UIColor(red: 9 / 255, green: 10 / 255, blue: 14 / 255, alpha: 1)
      let icon = UIImageView(image: UIImage(systemName: "lock.fill"))
      icon.tintColor = UIColor(red: 200 / 255, green: 1, blue: 100 / 255, alpha: 1)
      icon.contentMode = .scaleAspectFit
      icon.translatesAutoresizingMaskIntoConstraints = false
      overlay.addSubview(icon)
      NSLayoutConstraint.activate([
        icon.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
        icon.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        icon.widthAnchor.constraint(equalToConstant: 58),
        icon.heightAnchor.constraint(equalToConstant: 58),
      ])
      window.addSubview(overlay)
      self.privacyOverlay = overlay
    }
  }

  private func removePrivacyOverlay() {
    DispatchQueue.main.async { [weak self] in
      self?.privacyOverlay?.removeFromSuperview()
      self?.privacyOverlay = nil
    }
  }

  private static var keyWindow: UIWindow? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
  }

  private static var topViewController: UIViewController? {
    var controller = keyWindow?.rootViewController
    while true {
      if let presented = controller?.presentedViewController {
        controller = presented
      } else if let navigation = controller as? UINavigationController {
        controller = navigation.visibleViewController
      } else if let tabs = controller as? UITabBarController {
        controller = tabs.selectedViewController
      } else {
        return controller
      }
    }
  }

  private func presentShare(_ values: [Any], cleanup: @escaping () -> Void = {}) {
    DispatchQueue.main.async {
      guard !values.isEmpty, let presenter = Self.topViewController else {
        cleanup()
        return
      }
      let sheet = UIActivityViewController(activityItems: values, applicationActivities: nil)
      sheet.completionWithItemsHandler = { _, _, _, _ in cleanup() }
      if let popover = sheet.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(
          x: presenter.view.bounds.midX,
          y: presenter.view.bounds.maxY - 30,
          width: 1,
          height: 1
        )
      }
      presenter.present(sheet, animated: true)
    }
  }

  private func shareText(_ text: String?, result: @escaping FlutterResult) {
    guard let text, !text.isEmpty else {
      result(FlutterError(code: "SHARE_EMPTY", message: "Aucun contenu à partager.", details: nil))
      return
    }
    presentShare([text])
    result(nil)
  }

  private func shareAssets(ids: [String], result: @escaping FlutterResult) {
    let assets = fetchAssets(ids)
    guard !assets.isEmpty else {
      result(FlutterError(code: "NO_MEDIA", message: "Aucun média à partager.", details: nil))
      return
    }
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("lume-share-\(UUID().uuidString)", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      result(FlutterError(code: "SHARE_CACHE", message: error.localizedDescription, details: nil))
      return
    }
    exportAssets(assets, directory: directory, index: 0, urls: []) { [weak self] urls in
      guard self != nil else { return }
      if urls.isEmpty {
        try? FileManager.default.removeItem(at: directory)
        result(FlutterError(code: "SHARE_FAILED", message: "Les originaux sont inaccessibles.", details: nil))
        return
      }
      self?.presentShare(urls) {
        try? FileManager.default.removeItem(at: directory)
      }
      result(nil)
    }
  }

  private func exportAssets(
    _ assets: [PHAsset],
    directory: URL,
    index: Int,
    urls: [URL],
    completion: @escaping ([URL]) -> Void
  ) {
    guard index < assets.count else {
      completion(urls)
      return
    }
    let asset = assets[index]
    guard let resource = preferredResource(for: asset) else {
      exportAssets(assets, directory: directory, index: index + 1, urls: urls, completion: completion)
      return
    }
    let safeName = uniqueFileName(resource.originalFilename, index: index)
    let target = directory.appendingPathComponent(safeName)
    let options = PHAssetResourceRequestOptions()
    options.isNetworkAccessAllowed = true
    resourceManager.writeData(for: resource, toFile: target, options: options) { [weak self] error in
      var next = urls
      if error == nil { next.append(target) }
      self?.exportAssets(
        assets,
        directory: directory,
        index: index + 1,
        urls: next,
        completion: completion
      )
    }
  }

  private func updateImageDates(_ updates: [[String: Any]], result: @escaping FlutterResult) {
    let ids = updates.compactMap { $0["id"] as? String }
    let assets = Dictionary(uniqueKeysWithValues: fetchAssets(ids).map { ($0.localIdentifier, $0) })
    let valid = updates.compactMap { update -> (PHAsset, Date)? in
      guard
        let id = update["id"] as? String,
        let milliseconds = update["timestamp"] as? NSNumber,
        let asset = assets[id]
      else { return nil }
      return (asset, Date(timeIntervalSince1970: milliseconds.doubleValue / 1000))
    }
    guard !valid.isEmpty else {
      result([])
      return
    }
    PHPhotoLibrary.shared().performChanges({
      for (asset, date) in valid {
        PHAssetChangeRequest(for: asset).creationDate = date
      }
    }) { success, error in
      DispatchQueue.main.async {
        if success {
          result(valid.map { $0.0.localIdentifier })
        } else {
          result(FlutterError(code: "DATE_UPDATE_FAILED", message: error?.localizedDescription, details: nil))
        }
      }
    }
  }

  private func getImageTakenDates(result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      let all = PHAsset.fetchAssets(with: nil)
      var dates: [String: Double] = [:]
      dates.reserveCapacity(all.count)
      all.enumerateObjects { asset, _, _ in
        if let date = asset.creationDate {
          dates[asset.localIdentifier] = date.timeIntervalSince1970 * 1000
        }
      }
      DispatchQueue.main.async { result(dates) }
    }
  }

  private func importPrivateImages(_ ids: [String], result: @escaping FlutterResult) {
    let assets = fetchAssets(ids).filter { $0.mediaType == .image }
    guard !assets.isEmpty else {
      result([])
      return
    }
    let directory = privateDirectory()
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      result(FlutterError(code: "PRIVATE_DIRECTORY", message: error.localizedDescription, details: nil))
      return
    }
    copyPrivateAssets(assets, directory: directory, index: 0, copies: []) { copies in
      guard copies.count == assets.count else {
        copies.forEach { try? FileManager.default.removeItem(atPath: $0["path"] as? String ?? "") }
        result(FlutterError(code: "PRIVATE_COPY_FAILED", message: "Toutes les photos n’ont pas pu être copiées.", details: nil))
        return
      }
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.deleteAssets(assets as NSArray)
      }) { success, error in
        DispatchQueue.main.async {
          if success {
            result(copies)
          } else {
            copies.forEach { try? FileManager.default.removeItem(atPath: $0["path"] as? String ?? "") }
            result(FlutterError(code: "PRIVATE_DELETE_FAILED", message: error?.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private func copyPrivateAssets(
    _ assets: [PHAsset],
    directory: URL,
    index: Int,
    copies: [[String: Any]],
    completion: @escaping ([[String: Any]]) -> Void
  ) {
    guard index < assets.count else {
      completion(copies)
      return
    }
    let asset = assets[index]
    guard let resource = preferredResource(for: asset) else {
      completion(copies)
      return
    }
    let identifier = "private-\(UUID().uuidString)"
    let suffix = (resource.originalFilename as NSString).pathExtension.isEmpty
      ? "jpg"
      : (resource.originalFilename as NSString).pathExtension
    let target = directory.appendingPathComponent("\(identifier).\(suffix)")
    let options = PHAssetResourceRequestOptions()
    options.isNetworkAccessAllowed = true
    resourceManager.writeData(for: resource, toFile: target, options: options) { [weak self] error in
      guard error == nil else {
        completion(copies)
        return
      }
      var next = copies
      next.append([
        "id": identifier,
        "path": target.path,
        "name": resource.originalFilename,
        "timestamp": (asset.creationDate ?? Date()).timeIntervalSince1970 * 1000,
      ])
      self?.copyPrivateAssets(
        assets,
        directory: directory,
        index: index + 1,
        copies: next,
        completion: completion
      )
    }
  }

  private func restorePrivateImage(_ arguments: [String: Any], result: @escaping FlutterResult) {
    guard let path = arguments["path"] as? String else {
      result(FlutterError(code: "PRIVATE_FILE_MISSING", message: "La photo privée est introuvable.", details: nil))
      return
    }
    saveFileToPhotos(
      path: path,
      name: arguments["name"] as? String,
      isVideo: false,
      timestamp: arguments["timestamp"] as? NSNumber,
      albumName: "Lume restaurées",
      result: result
    )
  }

  private func saveSharedMedia(_ arguments: [String: Any], result: @escaping FlutterResult) {
    guard let path = arguments["path"] as? String else {
      result(FlutterError(code: "MEDIA_FILE_MISSING", message: "Le fichier téléchargé est introuvable.", details: nil))
      return
    }
    saveFileToPhotos(
      path: path,
      name: arguments["name"] as? String,
      isVideo: arguments["isVideo"] as? Bool ?? false,
      timestamp: arguments["takenAt"] as? NSNumber,
      albumName: "Lume partagés",
      result: result
    )
  }

  private func saveFileToPhotos(
    path: String,
    name: String?,
    isVideo: Bool,
    timestamp: NSNumber?,
    albumName: String,
    result: @escaping FlutterResult
  ) {
    let source = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: source.path) else {
      result(FlutterError(code: "MEDIA_FILE_MISSING", message: "Le fichier est introuvable.", details: nil))
      return
    }
    ensureAlbum(named: albumName) { album in
      var identifier: String?
      PHPhotoLibrary.shared().performChanges({
        let request = PHAssetCreationRequest.forAsset()
        if let timestamp {
          request.creationDate = Date(timeIntervalSince1970: timestamp.doubleValue / 1000)
        }
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = name
        request.addResource(with: isVideo ? .video : .photo, fileURL: source, options: options)
        let placeholder = request.placeholderForCreatedAsset
        identifier = placeholder?.localIdentifier
        if let album, let placeholder {
          PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
        }
      }) { success, error in
        DispatchQueue.main.async {
          if success && identifier != nil {
            result(true)
          } else {
            result(FlutterError(code: "MEDIA_SAVE_FAILED", message: error?.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private func resolvePlace(_ arguments: [String: Any], result: @escaping FlutterResult) {
    guard
      let latitude = arguments["latitude"] as? NSNumber,
      let longitude = arguments["longitude"] as? NSNumber
    else {
      result(nil)
      return
    }
    let location = CLLocation(latitude: latitude.doubleValue, longitude: longitude.doubleValue)
    CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "fr_FR")) { places, _ in
      let place = places?.first
      let value = place?.locality ?? place?.subAdministrativeArea ?? place?.administrativeArea ?? place?.country
      DispatchQueue.main.async { result(value) }
    }
  }

  private func fetchAssets(_ ids: [String]) -> [PHAsset] {
    guard !ids.isEmpty else { return [] }
    let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
    var byId: [String: PHAsset] = [:]
    fetched.enumerateObjects { byId[$0.localIdentifier] = $0 }
    return ids.compactMap { byId[$0] }
  }

  private func preferredResource(for asset: PHAsset) -> PHAssetResource? {
    let resources = PHAssetResource.assetResources(for: asset)
    if asset.mediaType == .video {
      return resources.first(where: { $0.type == .fullSizeVideo })
        ?? resources.first(where: { $0.type == .video })
        ?? resources.first
    }
    return resources.first(where: { $0.type == .fullSizePhoto })
      ?? resources.first(where: { $0.type == .photo })
      ?? resources.first
  }

  private func uniqueFileName(_ name: String, index: Int) -> String {
    let cleaned = name.replacingOccurrences(of: "/", with: "-")
    return "\(index)-\(cleaned.isEmpty ? "media" : cleaned)"
  }

  private func thumbnailCacheDirectory() -> URL {
    let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    let directory = root.appendingPathComponent("lume_thumbnails_v2", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func privateDirectory() -> URL {
    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return root.appendingPathComponent("private_gallery", isDirectory: true)
  }

  private func ensureAlbum(named name: String, completion: @escaping (PHAssetCollection?) -> Void) {
    let options = PHFetchOptions()
    options.predicate = NSPredicate(format: "localizedTitle = %@", name)
    if let existing = PHAssetCollection.fetchAssetCollections(
      with: .album,
      subtype: .any,
      options: options
    ).firstObject {
      completion(existing)
      return
    }
    var identifier: String?
    PHPhotoLibrary.shared().performChanges({
      identifier = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
        .placeholderForCreatedAssetCollection.localIdentifier
    }) { _, _ in
      let album = identifier.flatMap {
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0], options: nil).firstObject
      }
      completion(album)
    }
  }

  // MARK: - Local photo intelligence

  private struct ImageMetrics {
    let brightness: Double
    let contrast: Double
    let saturation: Double
    let sharpness: Double
    let perceptualHash: String
  }

  private func getPhotoInsights(_ items: [[String: Any]], result: @escaping FlutterResult) {
    analyzeItems(items, index: 0, values: []) { values in
      DispatchQueue.main.async { result(values) }
    }
  }

  private func analyzeItems(
    _ items: [[String: Any]],
    index: Int,
    values: [[String: Any]],
    completion: @escaping ([[String: Any]]) -> Void
  ) {
    guard index < items.count else {
      completion(values)
      return
    }
    guard let id = items[index]["id"] as? String else {
      analyzeItems(items, index: index + 1, values: values, completion: completion)
      return
    }
    let modified = (items[index]["modified"] as? NSNumber)?.int64Value ?? 0
    if let cached = readInsightCache(id: id, modified: modified) {
      analyzeItems(items, index: index + 1, values: values + [cached], completion: completion)
      return
    }
    guard let asset = fetchAssets([id]).first else {
      analyzeItems(items, index: index + 1, values: values, completion: completion)
      return
    }
    let options = PHImageRequestOptions()
    options.isNetworkAccessAllowed = true
    options.deliveryMode = .highQualityFormat
    options.resizeMode = .fast
    imageManager.requestImage(
      for: asset,
      targetSize: CGSize(width: 1280, height: 1280),
      contentMode: .aspectFit,
      options: options
    ) { [weak self] image, info in
      guard let self else { return }
      if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
      var next = values
      if let image, let cgImage = self.normalizedCGImage(image) {
        let insight = self.buildInsight(asset: asset, image: cgImage)
        next.append(insight)
        self.writeInsightCache(insight, id: id, modified: modified)
      }
      self.analyzeItems(items, index: index + 1, values: next, completion: completion)
    }
  }

  private func buildInsight(asset: PHAsset, image: CGImage) -> [String: Any] {
    let metrics = imageMetrics(image)
    let resources = PHAssetResource.assetResources(for: asset)
    let filename = resources.first?.originalFilename.lowercased() ?? ""
    let cameraPrefixes = ["img_", "dsc_", "dscf", "pxl_", "mvimg_", "photo_"]
    let cameraCaptured = !asset.mediaSubtypes.contains(.photoScreenshot)
      && cameraPrefixes.contains(where: { filename.hasPrefix($0) })
    var value: [String: Any] = [
      "id": asset.localIdentifier,
      "analysisVersion": 4,
      "visionAvailable": true,
      "cameraCaptured": cameraCaptured,
      "brightness": metrics.brightness,
      "contrast": metrics.contrast,
      "saturation": metrics.saturation,
      "sharpness": metrics.sharpness,
      "perceptualHash": metrics.perceptualHash,
      "faces": detectFaces(image),
    ]
    if let location = asset.location {
      value["latitude"] = location.coordinate.latitude
      value["longitude"] = location.coordinate.longitude
    }
    return value
  }

  private func detectFaces(_ image: CGImage) -> [[String: Any]] {
    let request = VNDetectFaceRectanglesRequest()
    do {
      try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
    } catch {
      return []
    }
    let observations = (request.results ?? [])
      .sorted { $0.confidence > $1.confidence }
      .prefix(24)
    return observations.compactMap { face in
      let box = face.boundingBox
      let x = max(0, Int(box.minX * CGFloat(image.width)))
      let y = max(0, Int((1 - box.maxY) * CGFloat(image.height)))
      let width = min(image.width - x, max(1, Int(box.width * CGFloat(image.width))))
      let height = min(image.height - y, max(1, Int(box.height * CGFloat(image.height))))
      guard min(width, height) >= 34,
            let crop = image.cropping(
              to: CGRect(
                x: CGFloat(x),
                y: CGFloat(y),
                width: CGFloat(width),
                height: CGFloat(height)
              )
            )
      else { return nil }
      let embedding = normalizedPixelVector(crop, width: 16, height: 8)
      guard embedding.count == 128 else { return nil }
      let cropMetrics = imageMetrics(crop)
      let relativeSize = min(1, Double(min(width, height)) / 210)
      let quality = min(
        1,
        Double(face.confidence) * 0.38 + cropMetrics.sharpness * 0.38 + relativeSize * 0.24
      )
      guard quality >= 0.22 else { return nil }
      return [
        "embedding": embedding,
        "quality": quality,
        "confidence": Double(face.confidence),
        "box": [Double(box.minX), Double(1 - box.maxY), Double(box.width), Double(box.height)],
      ]
    }
  }

  private func imageMetrics(_ image: CGImage) -> ImageMetrics {
    let width = 96
    let height = 96
    guard let pixels = rgbaPixels(image, width: width, height: height) else {
      return ImageMetrics(
        brightness: 0.5,
        contrast: 0.5,
        saturation: 0.5,
        sharpness: 0.5,
        perceptualHash: "0000000000000000"
      )
    }
    var luminance = [Double](repeating: 0, count: width * height)
    var sum = 0.0
    var saturationSum = 0.0
    for index in 0..<(width * height) {
      let offset = index * 4
      let red = Double(pixels[offset])
      let green = Double(pixels[offset + 1])
      let blue = Double(pixels[offset + 2])
      let value = red * 0.299 + green * 0.587 + blue * 0.114
      luminance[index] = value
      sum += value
      let maximum = max(red, max(green, blue))
      let minimum = min(red, min(green, blue))
      saturationSum += maximum <= 0 ? 0 : (maximum - minimum) / maximum
    }
    let mean = sum / Double(luminance.count)
    var variance = 0.0
    var gradient = 0.0
    var gradientCount = 0
    for y in 0..<height {
      for x in 0..<width {
        let index = y * width + x
        let delta = luminance[index] - mean
        variance += delta * delta
        if x > 0 {
          gradient += abs(luminance[index] - luminance[index - 1])
          gradientCount += 1
        }
        if y > 0 {
          gradient += abs(luminance[index] - luminance[index - width])
          gradientCount += 1
        }
      }
    }
    let averageGradient = gradient / Double(max(1, gradientCount))
    return ImageMetrics(
      brightness: min(1, max(0, mean / 255)),
      contrast: min(1, max(0, sqrt(variance / Double(luminance.count)) / 72)),
      saturation: min(1, max(0, saturationSum / Double(luminance.count))),
      sharpness: min(1, max(0, log(1 + averageGradient) / log(33))),
      perceptualHash: differenceHash(image)
    )
  }

  private func differenceHash(_ image: CGImage) -> String {
    guard let pixels = rgbaPixels(image, width: 9, height: 8) else {
      return "0000000000000000"
    }
    var hash: UInt64 = 0
    var bit: UInt64 = 0
    for y in 0..<8 {
      var previous = pixelLuminance(pixels, index: y * 9)
      for x in 1..<9 {
        let current = pixelLuminance(pixels, index: y * 9 + x)
        if previous > current { hash |= UInt64(1) << bit }
        previous = current
        bit += 1
      }
    }
    return String(format: "%016llx", hash)
  }

  private func normalizedPixelVector(_ image: CGImage, width: Int, height: Int) -> [Int] {
    guard let pixels = rgbaPixels(image, width: width, height: height) else { return [] }
    var values = (0..<(width * height)).map { pixelLuminance(pixels, index: $0) }
    let mean = values.reduce(0, +) / Double(values.count)
    let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
    let deviation = max(7, sqrt(variance))
    values = values.map { ($0 - mean) / (deviation * 2.5) }
    return values.map { Int(round(min(1, max(-1, $0)) * 127)) }
  }

  private func rgbaPixels(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    guard let context = CGContext(
      data: &pixels,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    context.interpolationQuality = .medium
    context.draw(
      image,
      in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
    )
    return pixels
  }

  private func pixelLuminance(_ pixels: [UInt8], index: Int) -> Double {
    let offset = index * 4
    return Double(pixels[offset]) * 0.299
      + Double(pixels[offset + 1]) * 0.587
      + Double(pixels[offset + 2]) * 0.114
  }

  private func normalizedCGImage(_ image: UIImage) -> CGImage? {
    guard let input = CIImage(image: image, options: [.applyOrientationProperty: true]) else {
      return image.cgImage
    }
    return ciContext.createCGImage(input, from: input.extent)
  }

  private func insightCacheDirectory() -> URL {
    let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    let directory = root.appendingPathComponent("lume_insights_ios_v4", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func insightCacheURL(id: String, modified: Int64) -> URL {
    let digest = SHA256.hash(data: Data("\(id):\(modified):4".utf8))
      .map { String(format: "%02x", $0) }
      .joined()
    return insightCacheDirectory().appendingPathComponent("\(digest).json")
  }

  private func readInsightCache(id: String, modified: Int64) -> [String: Any]? {
    let url = insightCacheURL(id: id, modified: modified)
    guard
      let data = try? Data(contentsOf: url),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return object
  }

  private func writeInsightCache(_ value: [String: Any], id: String, modified: Int64) {
    guard let data = try? JSONSerialization.data(withJSONObject: value) else { return }
    try? data.write(to: insightCacheURL(id: id, modified: modified), options: .atomic)
  }

  private func clearPhotoInsights(result: @escaping FlutterResult) {
    let directory = insightCacheDirectory()
    do {
      try FileManager.default.removeItem(at: directory)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      result(true)
    } catch {
      result(FlutterError(code: "INSIGHT_CLEAR_FAILED", message: error.localizedDescription, details: nil))
    }
  }

  // MARK: - Non-destructive photo editor

  private func editImage(_ arguments: [String: Any], result: @escaping FlutterResult) {
    guard
      let id = arguments["id"] as? String,
      let asset = fetchAssets([id]).first
    else {
      result(FlutterError(code: "EDIT_INVALID_IMAGE", message: "Cette photo ne peut pas être modifiée.", details: nil))
      return
    }
    let options = PHImageRequestOptions()
    options.isNetworkAccessAllowed = true
    options.deliveryMode = .highQualityFormat
    options.version = .current
    imageManager.requestImageDataAndOrientation(for: asset, options: options) { [weak self] data, _, _, _ in
      guard let self, let data, let source = UIImage(data: data), var image = CIImage(
        image: source,
        options: [.applyOrientationProperty: true]
      ) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "EDIT_DECODE_FAILED", message: "Impossible de décoder cette photo.", details: nil))
        }
        return
      }
      image = self.applyGeometry(image, arguments: arguments)
      image = self.applyTone(image, arguments: arguments)
      guard
        let output = self.ciContext.createCGImage(image, from: image.extent.integral),
        let jpeg = UIImage(cgImage: output).jpegData(compressionQuality: 0.94)
      else {
        DispatchQueue.main.async {
          result(FlutterError(code: "EDIT_RENDER_FAILED", message: "Impossible de créer la photo modifiée.", details: nil))
        }
        return
      }
      let target = FileManager.default.temporaryDirectory
        .appendingPathComponent("Lume_\(UUID().uuidString).jpg")
      do {
        try jpeg.write(to: target, options: .atomic)
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "EDIT_WRITE_FAILED", message: error.localizedDescription, details: nil))
        }
        return
      }
      let timestamp = arguments["timestamp"] as? NSNumber
      self.ensureAlbum(named: "Lume • Éditions") { album in
        var identifier: String?
        PHPhotoLibrary.shared().performChanges({
          let creation = PHAssetCreationRequest.forAsset()
          creation.creationDate = timestamp.map {
            Date(timeIntervalSince1970: $0.doubleValue / 1000)
          }
          let resource = PHAssetResourceCreationOptions()
          resource.originalFilename = "Lume_édition.jpg"
          creation.addResource(with: .photo, fileURL: target, options: resource)
          let placeholder = creation.placeholderForCreatedAsset
          identifier = placeholder?.localIdentifier
          if let album, let placeholder {
            PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
          }
        }) { success, error in
          try? FileManager.default.removeItem(at: target)
          DispatchQueue.main.async {
            if success, let identifier {
              result(identifier)
            } else {
              result(FlutterError(code: "EDIT_SAVE_FAILED", message: error?.localizedDescription, details: nil))
            }
          }
        }
      }
    }
  }

  private func applyGeometry(_ source: CIImage, arguments: [String: Any]) -> CIImage {
    var image = normalizedExtent(source)
    if arguments["flipHorizontal"] as? Bool == true {
      image = normalizedExtent(
        image.transformed(
          by: CGAffineTransform(translationX: image.extent.width, y: 0)
            .scaledBy(x: -1, y: 1)
        )
      )
    }
    let rotation = ((arguments["rotation"] as? NSNumber)?.intValue ?? 0) % 4
    if rotation != 0 {
      image = normalizedExtent(
        image.transformed(by: CGAffineTransform(rotationAngle: CGFloat(rotation) * .pi / 2))
      )
    }
    let extent = image.extent
    if
      let left = (arguments["cropLeft"] as? NSNumber)?.doubleValue,
      let top = (arguments["cropTop"] as? NSNumber)?.doubleValue,
      let right = (arguments["cropRight"] as? NSNumber)?.doubleValue,
      let bottom = (arguments["cropBottom"] as? NSNumber)?.doubleValue
    {
      let safeLeft = min(0.99, max(0, left))
      let safeTop = min(0.99, max(0, top))
      let safeRight = min(1, max(safeLeft + 0.01, right))
      let safeBottom = min(1, max(safeTop + 0.01, bottom))
      let crop = CGRect(
        x: extent.minX + extent.width * CGFloat(safeLeft),
        y: extent.minY + extent.height * CGFloat(1 - safeBottom),
        width: extent.width * CGFloat(safeRight - safeLeft),
        height: extent.height * CGFloat(safeBottom - safeTop)
      )
      image = normalizedExtent(image.cropped(to: crop))
    } else if let aspect = (arguments["cropAspect"] as? NSNumber)?.doubleValue, aspect > 0 {
      let current = Double(extent.width / extent.height)
      let anchorX = min(1, max(0, (arguments["cropX"] as? NSNumber)?.doubleValue ?? 0.5))
      let anchorY = min(1, max(0, (arguments["cropY"] as? NSNumber)?.doubleValue ?? 0.5))
      var crop = extent
      if current > aspect {
        crop.size.width = extent.height * CGFloat(aspect)
        crop.origin.x = extent.minX + (extent.width - crop.width) * CGFloat(anchorX)
      } else if current < aspect {
        crop.size.height = extent.width / CGFloat(aspect)
        crop.origin.y = extent.minY + (extent.height - crop.height) * CGFloat(1 - anchorY)
      }
      image = normalizedExtent(image.cropped(to: crop))
    }
    return image
  }

  private func applyTone(_ source: CIImage, arguments: [String: Any]) -> CIImage {
    let preset = presetTone(arguments["filter"] as? String ?? "original")
    let brightness = min(1, max(-1, ((arguments["brightness"] as? NSNumber)?.doubleValue ?? 0) + preset[0]))
    let contrast = min(1, max(-1, ((arguments["contrast"] as? NSNumber)?.doubleValue ?? 0) + preset[1]))
    let saturation = min(1, max(-1, ((arguments["saturation"] as? NSNumber)?.doubleValue ?? 0) + preset[2]))
    let warmth = min(1, max(-1, ((arguments["warmth"] as? NSNumber)?.doubleValue ?? 0) + preset[3]))
    let vignette = min(1, max(0, ((arguments["vignette"] as? NSNumber)?.doubleValue ?? 0) + preset[4]))
    var image = source
    if let controls = CIFilter(name: "CIColorControls") {
      controls.setValue(image, forKey: kCIInputImageKey)
      controls.setValue(brightness * 0.72, forKey: kCIInputBrightnessKey)
      controls.setValue(1 + contrast * 0.75, forKey: kCIInputContrastKey)
      controls.setValue(1 + saturation, forKey: kCIInputSaturationKey)
      image = controls.outputImage ?? image
    }
    if warmth != 0, let temperature = CIFilter(name: "CITemperatureAndTint") {
      temperature.setValue(image, forKey: kCIInputImageKey)
      temperature.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
      temperature.setValue(
        CIVector(x: CGFloat(6500 - warmth * 1800), y: 0),
        forKey: "inputTargetNeutral"
      )
      image = temperature.outputImage ?? image
    }
    if vignette > 0, let effect = CIFilter(name: "CIVignette") {
      effect.setValue(image, forKey: kCIInputImageKey)
      effect.setValue(vignette * 1.7, forKey: kCIInputIntensityKey)
      effect.setValue(min(image.extent.width, image.extent.height) * 0.72, forKey: kCIInputRadiusKey)
      image = effect.outputImage ?? image
    }
    return image.cropped(to: source.extent)
  }

  private func normalizedExtent(_ image: CIImage) -> CIImage {
    image.transformed(
      by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)
    )
  }

  private func presetTone(_ name: String) -> [Double] {
    switch name {
    case "pop": return [0.03, 0.16, 0.28, 0.03, 0.05]
    case "warm": return [0.03, 0.06, 0.08, 0.38, 0.04]
    case "cool": return [0.01, 0.08, 0.08, -0.38, 0.06]
    case "film": return [0.07, -0.08, -0.24, 0.22, 0.32]
    case "mono": return [0, 0.06, -1, 0, 0.08]
    case "noir": return [-0.04, 0.42, -1, 0, 0.38]
    case "fade": return [0.10, -0.20, -0.12, 0.10, 0.12]
    default: return [0, 0, 0, 0, 0]
    }
  }
}
