import AppIntents
import RushSDKit
import WidgetKit

/// Long-press > Edit Widget. Everything follows the app's settings; a widget can be pinned
/// to another station, so riders can keep one per station.
struct BoardConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Next Trolleys"
    static var description = IntentDescription("Follow the station in the app, or pick one for this widget.")

    @Parameter(title: "Station", default: .sameAsApp)
    var stationChoice: StationChoice

    /// The app's current settings, with this widget's station if one was picked.
    var settings: RiderSettings {
        var settings = SettingsStore(defaults: SharedSettings.defaults).load()
        if let station = stationChoice.campusStation { settings.stationId = station.rawValue }
        return settings
    }
}

enum StationChoice: String, AppEnum {
    case sameAsApp
    case utc
    case executiveDrive
    case ucsdHealth
    case centralCampus
    case vaMedicalCenter
    case nobelDrive

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Station"
    static var caseDisplayRepresentations: [StationChoice: DisplayRepresentation] = [
        .sameAsApp: "Same as App",
        .utc: "UTC",
        .executiveDrive: "Executive Drive",
        .ucsdHealth: "UCSD Health La Jolla",
        .centralCampus: "UCSD Central Campus",
        .vaMedicalCenter: "VA Medical Center",
        .nobelDrive: "Nobel Drive",
    ]

    /// nil follows the app.
    var campusStation: CampusStation? {
        switch self {
        case .sameAsApp: return nil
        case .utc: return .utc
        case .executiveDrive: return .executiveDrive
        case .ucsdHealth: return .ucsdHealth
        case .centralCampus: return .centralCampus
        case .vaMedicalCenter: return .vaMedicalCenter
        case .nobelDrive: return .nobelDrive
        }
    }
}
