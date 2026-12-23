import Foundation
import Combine
import CoreLocation

@MainActor
final class WeatherService: NSObject, ObservableObject {
    private let locationManager = CLLocationManager()
    private var locationContinuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func fetchWeather() async throws -> WeatherReport {
        let location = await requestOneShotLocation()
        // Fallback: Ho Chi Minh City coordinates when location permission is denied
        let lat = location?.coordinate.latitude ?? 10.8231
        let lon = location?.coordinate.longitude ?? 106.6297
        let cityName = location != nil ? await reverseGeocodeCity(location!) : "TP. Hồ Chí Minh"

        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,relative_humidity_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5"
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }

        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")

        var forecasts: [DailyWeatherForecast] = []
        let count = min(
            decoded.daily.time.count,
            min(decoded.daily.weather_code.count, min(decoded.daily.temperature_2m_min.count, decoded.daily.temperature_2m_max.count))
        )
        for i in 0..<count {
            let date = dateFormatter.date(from: decoded.daily.time[i]) ?? Calendar.current.date(byAdding: .day, value: i, to: Date()) ?? Date()
            forecasts.append(DailyWeatherForecast(
                date: date,
                minTempC: Int(decoded.daily.temperature_2m_min[i].rounded()),
                maxTempC: Int(decoded.daily.temperature_2m_max[i].rounded()),
                condition: WeatherCondition.fromWMO(code: decoded.daily.weather_code[i])
            ))
        }

        return WeatherReport(
            cityName: cityName,
            currentTempC: Int(decoded.current.temperature_2m.rounded()),
            condition: WeatherCondition.fromWMO(code: decoded.current.weather_code),
            humidity: decoded.current.relative_humidity_2m,
            aqi: 42,
            updatedAt: Date(),
            forecasts: forecasts
        )
    }

    private func requestOneShotLocation() async -> CLLocation? {
        let status = locationManager.authorizationStatus
        if status == .denied || status == .restricted {
            return nil
        }
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return await withCheckedContinuation { continuation in
            locationContinuation = continuation
            locationManager.requestLocation()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if let cont = self?.locationContinuation {
                    self?.locationContinuation = nil
                    cont.resume(returning: nil)
                }
            }
        }
    }

    private func reverseGeocodeCity(_ location: CLLocation) async -> String {
        do {
            let placemarks = try await CLGeocoder().reverseGeocodeLocation(location)
            if let city = placemarks.first?.locality ?? placemarks.first?.administrativeArea {
                return city
            }
        } catch {
            // Fall through to generic name
        }
        return "Vị trí hiện tại"
    }
}

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let first = locations.first
        Task { @MainActor in
            if let cont = self.locationContinuation {
                self.locationContinuation = nil
                cont.resume(returning: first)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if let cont = self.locationContinuation {
                self.locationContinuation = nil
                cont.resume(returning: nil)
            }
        }
    }
}

private struct OpenMeteoResponse: Decodable {
    let current: CurrentBlock
    let daily: DailyBlock

    struct CurrentBlock: Decodable {
        let temperature_2m: Double
        let relative_humidity_2m: Int
        let weather_code: Int
    }

    struct DailyBlock: Decodable {
        let time: [String]
        let weather_code: [Int]
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
    }
}
