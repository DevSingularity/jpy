import SwiftUI

struct WeatherView: View {
    let model: WeatherModel
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.weather.symbol, title: ActivityID.weather.title) }
    }
}
