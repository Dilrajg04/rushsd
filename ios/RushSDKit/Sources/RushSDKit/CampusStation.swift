import Foundation

/// Stations a widget can be set to. Widget settings need a fixed list; a test checks it
/// against the API's `/v1/stations` contract fixture.
public enum CampusStation: String, CaseIterable, Sendable {
    case utc
    case executiveDrive = "executive-drive"
    case ucsdHealth = "ucsd-health"
    case centralCampus = "central-campus"
    case vaMedicalCenter = "va-medical-center"
    case nobelDrive = "nobel-drive"
}
