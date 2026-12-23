import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let deviceChannelName = "com.hdl.hdl_cam/device"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let deviceChannel = FlutterMethodChannel(
      name: deviceChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    deviceChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setKeepScreenOn":
        let args = call.arguments as? [String: Any]
        let enabled = args?["enabled"] as? Bool ?? false
        DispatchQueue.main.async {
          UIApplication.shared.isIdleTimerDisabled = enabled
        }
        result(true)

      case "getUltraWideInfo":
        result(self?.getUltraWideCameraInfo() ?? [
          "hasLogicalZoomOut": false,
          "minZoomRatio": 1.0,
          "primaryCameraId": "",
          "ultraWideCameraId": "",
          "ultraWideZoomFactor": 1.0
        ])

      case "shareImages":
        guard let args = call.arguments as? [String: Any],
              let paths = args["paths"] as? [String] else {
          result(false)
          return
        }
        let images = paths.compactMap { UIImage(contentsOfFile: $0) }
        guard !images.isEmpty else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          guard let presenter = self?.activeTopViewController() else {
            result(false)
            return
          }
          let activityVC = UIActivityViewController(
            activityItems: images,
            applicationActivities: nil
          )
          if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
              x: presenter.view.bounds.midX,
              y: presenter.view.bounds.midY,
              width: 0,
              height: 0
            )
            popover.permittedArrowDirections = []
          }
          presenter.present(activityVC, animated: true, completion: nil)
          result(true)
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func activeTopViewController() -> UIViewController? {
    let sceneRoot = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow })?.rootViewController
    guard var top = sceneRoot ?? window?.rootViewController else {
      return nil
    }
    while let presented = top.presentedViewController {
      top = presented
    }
    return top
  }

  private func getUltraWideCameraInfo() -> [String: Any] {
    var primaryId = ""
    var ultraWideId = ""

    if #available(iOS 13.0, *) {
      let wideSession = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera],
        mediaType: .video,
        position: .back
      )
      primaryId = wideSession.devices.first?.uniqueID ?? ""

      let ultraWideSession = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInUltraWideCamera],
        mediaType: .video,
        position: .back
      )
      if let ultraWide = ultraWideSession.devices.first {
        ultraWideId = ultraWide.uniqueID
      }
    }

    let hasUltraWide = !ultraWideId.isEmpty
    return [
      "hasLogicalZoomOut": false,
      "minZoomRatio": hasUltraWide ? 0.5 : 1.0,
      "primaryCameraId": primaryId,
      "ultraWideCameraId": ultraWideId,
      "ultraWideZoomFactor": hasUltraWide ? 0.5 : 1.0
    ]
  }
}
