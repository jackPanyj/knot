import CoreLocation
import Foundation

/// 天气的自动定位：系统定位服务拿大概位置（精度一公里就够），再用系统反查城市名。
/// 第一次用会弹系统的定位授权；结果在内存里记 3 小时。发给天气服务的坐标只保留两位小数（约一公里）
@MainActor
final class WeatherLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherLocator()

    enum Status: Equatable { case unknown, located(String), denied, failed }
    /// 设置页显示：定位到哪了 / 没权限
    @Published private(set) var status: Status = .unknown

    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []
    private var cached: (place: WeatherWidget.Place, at: Date)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var isDenied: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    func locate(now: Date = Date()) async -> WeatherWidget.Place? {
        if let c = cached, now.timeIntervalSince(c.at) < 3 * 3600 { return c.place }
        guard !AppDelegate.isRunningTests else { return nil }
        if isDenied { status = .denied; return nil }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        guard let loc = await currentLocation() else {
            status = isDenied ? .denied : .failed
            knotLog("weather: location unavailable", level: "warn")
            return nil
        }
        let name = (try? await CLGeocoder().reverseGeocodeLocation(loc))?.first.flatMap { $0.locality ?? $0.subAdministrativeArea ?? $0.administrativeArea }
            ?? String(localized: "当前位置")
        let round = { (v: Double) in (v * 100).rounded() / 100 }
        let place = WeatherWidget.Place(name: name, latitude: round(loc.coordinate.latitude), longitude: round(loc.coordinate.longitude))
        cached = (place, now)
        status = .located(name)
        return place
    }

    /// 要一次位置；授权框开着没点的话最多等 30 秒，下次刷新再试
    private func currentLocation() async -> CLLocation? {
        await withCheckedContinuation { c in
            waiting.append(c)
            guard waiting.count == 1 else { return }
            manager.requestLocation()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                self?.finish(nil)
            }
        }
    }

    private func finish(_ loc: CLLocation?) {
        let w = waiting
        waiting = []
        for c in w { c.resume(returning: loc) }
    }

    // 代理回调在创建 manager 的线程（主线程）上
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        MainActor.assumeIsolated { finish(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            if isDenied { status = .denied; finish(nil) }
            else if !waiting.isEmpty, self.manager.authorizationStatus == .authorizedAlways { self.manager.requestLocation() }
        }
    }
}
