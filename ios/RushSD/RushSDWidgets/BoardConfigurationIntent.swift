import AppIntents
import RushSDKit
import WidgetKit

/// Long-press > Edit Widget. Free Apple accounts have no App Groups, so each widget
/// holds its own settings instead of reading the app's.
struct BoardConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Next Trolleys"
    static var description = IntentDescription("Choose your station and walk time.")

    @Parameter(title: "Station", default: .centralCampus)
    var station: StationChoice

    /// Range matches `RiderSettings.walkRange`; App Intents needs literals here.
    @Parameter(title: "Walk (min)", default: 5, controlStyle: .stepper, inclusiveRange: (1, 30))
    var walkMinutes: Int

    @Parameter(title: "Show", default: .countdown)
    var display: DisplayChoice

    @Parameter(title: "Up label", default: "UTC")
    var northLabel: String

    @Parameter(title: "Down label", default: "Nobel")
    var southLabel: String

    var settings: RiderSettings {
        RiderSettings(
            stationId: station.campusStation.rawValue,
            northLabel: northLabel,
            southLabel: southLabel,
            walkMinutes: walkMinutes,
            displayMode: display == .clock ? .clock : .countdown
        )
    }
}

enum StationChoice: String, AppEnum {
    case utc
    case executiveDrive
    case ucsdHealth
    case centralCampus
    case vaMedicalCenter
    case nobelDrive

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Station"
    static var caseDisplayRepresentations: [StationChoice: DisplayRepresentation] = [
        .utc: "UTC",
        .executiveDrive: "Executive Drive",
        .ucsdHealth: "UCSD Health La Jolla",
        .centralCampus: "UCSD Central Campus",
        .vaMedicalCenter: "VA Medical Center",
        .nobelDrive: "Nobel Drive",
    ]

    var campusStation: CampusStation {
        switch self {
        case .utc: return .utc
        case .executiveDrive: return .executiveDrive
        case .ucsdHealth: return .ucsdHealth
        case .centralCampus: return .centralCampus
        case .vaMedicalCenter: return .vaMedicalCenter
        case .nobelDrive: return .nobelDrive
        }
    }
}

enum DisplayChoice: String, AppEnum {
    case countdown
    case clock

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Display"
    static var caseDisplayRepresentations: [DisplayChoice: DisplayRepresentation] = [
        .countdown: "Countdown",
        .clock: "Arrival time",
    ]
}
