/// What people can change about Clocks. Every value needs a default.
struct ClocksOptions: Codable, Equatable {
    enum TimeFormat: String, Codable, CaseIterable { case system, twelve, twentyFour }
    enum FullView: String, Codable, CaseIterable { case planner, list }

    /// nil until the list is first changed. Until then `PreferenceValues.clocks` decides.
    var places: [ClockPlace]?
    /// Replaces the city the Mac's time zone is named after.
    var homeName = ""
    var homeLabel = ""
    var homeHours = WorkingHours()
    var timeFormat = TimeFormat.system
    var fullView = FullView.planner
    /// Whom the planner compares with. The first clock when missing.
    var plannerPlace = ""
    var closedLeft = ClosedSlot.automatic
    var closedRight = ClosedSlot.automatic
    var closedShowsPeriod = false
}
