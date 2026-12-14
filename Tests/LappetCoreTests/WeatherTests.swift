import XCTest
@testable import LappetCore

final class WeatherTests: XCTestCase {
    func testPositionIsRoundedToATenthOfADegree() {
        XCTAssertEqual(WeatherService.rounded(12.3456), 12.3, accuracy: 0.0001)
        XCTAssertEqual(WeatherService.rounded(-7.96), -8.0, accuracy: 0.0001)
    }

    func testRequestCarriesOnlyTheRoundedPositionAndUnits() throws {
        let metric = OpenMeteoProvider(units: WeatherUnits(fahrenheit: false, milesPerHour: false))
        let url = try XCTUnwrap(metric.requestURL(latitude: 12.3, longitude: -45.6))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(url.host, "api.open-meteo.com")
        XCTAssertEqual(items.first { $0.name == "latitude" }?.value, "12.3")
        XCTAssertEqual(items.first { $0.name == "longitude" }?.value, "-45.6")
        XCTAssertEqual(Set(items.map(\.name)),
                       ["latitude", "longitude", "current", "hourly", "daily", "timezone", "forecast_days", "forecast_hours"])

        let imperial = OpenMeteoProvider(units: WeatherUnits(fahrenheit: true, milesPerHour: true))
        let other = try XCTUnwrap(imperial.requestURL(latitude: 1, longitude: 2)?.absoluteString)
        XCTAssertTrue(other.contains("temperature_unit=fahrenheit"))
        XCTAssertTrue(other.contains("wind_speed_unit=mph"))
    }

    func testDecodesAnOpenMeteoResponse() throws {
        let json = """
        {
          "utc_offset_seconds": 3600,
          "current": {"temperature_2m": 18.4, "apparent_temperature": 17.1, "weather_code": 3, "is_day": 1, "wind_speed_10m": 12.6},
          "hourly": {
            "time": ["2030-05-01T09:00", "2030-05-01T10:00", "2030-05-01T11:00"],
            "temperature_2m": [17.0, 18.4, null],
            "weather_code": [2, 3, 61],
            "precipitation_probability": [0, 20, 80],
            "is_day": [1, 1, 1]
          },
          "daily": {
            "time": ["2030-05-01", "2030-05-02"],
            "weather_code": [3, 61],
            "temperature_2m_max": [20.5, 16.0],
            "temperature_2m_min": [11.2, 9.8],
            "precipitation_probability_max": [30, 90]
          }
        }
        """
        // 10:10 local time at UTC+1.
        var components = DateComponents(year: 2030, month: 5, day: 1, hour: 9, minute: 10)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        let now = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: components))

        let units = WeatherUnits(fahrenheit: false, milesPerHour: false)
        let snapshot = try XCTUnwrap(OpenMeteoProvider.snapshot(from: Data(json.utf8), place: "Sampleville", units: units, now: now))
        XCTAssertEqual(snapshot.temp, 18.4)
        XCTAssertEqual(snapshot.code, 3)
        XCTAssertEqual(snapshot.windUnit, "km/h")
        XCTAssertEqual(snapshot.high, 20.5)
        XCTAssertEqual(snapshot.low, 11.2)
        XCTAssertEqual(snapshot.rainChance, 30)
        XCTAssertEqual(snapshot.place, "Sampleville")
        // The 09:00 hour is over, the 11:00 hour has no temperature: only 10:00 remains.
        XCTAssertEqual(snapshot.hours.map(\.temp), [18.4])
        // Today is folded into high/low; the list starts tomorrow.
        XCTAssertEqual(snapshot.days.map(\.code), [61])
    }

    func testGarbageIsNotAForecast() {
        XCTAssertNil(OpenMeteoProvider.snapshot(from: Data("not json".utf8), place: ""))
    }

    func testWeatherCodes() {
        XCTAssertEqual(WeatherCode.symbol(0, isDay: true), "sun.max.fill")
        XCTAssertEqual(WeatherCode.symbol(0, isDay: false), "moon.stars.fill")
        XCTAssertEqual(WeatherCode.symbol(95), "cloud.bolt.rain.fill")
        XCTAssertEqual(WeatherCode.symbol(1234), "cloud.fill")
        XCTAssertEqual(WeatherCode.degrees(21.6), "22°")
        // No "-0°".
        XCTAssertEqual(WeatherCode.degrees(-0.3), "0°")
    }

    func testDemoForecastUsesTheRequestedUnits() {
        let metric = DemoData.weather(units: WeatherUnits(fahrenheit: false, milesPerHour: false))
        let imperial = DemoData.weather(units: WeatherUnits(fahrenheit: true, milesPerHour: true))
        XCTAssertEqual(metric.temp, 21)
        XCTAssertEqual(imperial.temp, 69.8, accuracy: 0.01)
        XCTAssertEqual(imperial.windUnit, "mph")
        XCTAssertEqual(metric.hours.count, 12)
    }
}
