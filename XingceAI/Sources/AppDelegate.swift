import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = UIColor(red: 5 / 255, green: 11 / 255, blue: 22 / 255, alpha: 1)
        window.rootViewController = WebViewController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}
