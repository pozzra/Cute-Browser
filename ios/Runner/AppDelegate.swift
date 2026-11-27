import Flutter
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Background-play parity with Android:
    // `.playback` lets audio continue when the app is backgrounded / screen locked.
    // (Requires the `audio` UIBackgroundMode in Info.plist.)
    let audioSession = AVAudioSession.sharedInstance()
    do {
      try audioSession.setCategory(.playback, mode: .default, options: [])
      try audioSession.setActive(true)
    } catch {
      print("CuteBrowser: AVAudioSession setup failed: \(error)")
    }

    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Keep audio session active when app goes to background.
  override func applicationDidEnterBackground(_ application: UIApplication) {
    try? AVAudioSession.sharedInstance().setActive(true)
    super.applicationDidEnterBackground(application)
  }
}
