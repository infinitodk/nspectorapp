import SwiftUI

struct FindingsView: View {
    let inspection: Inspection
    let spaceID: Int
    var initialRoom: Int? = nil
    var body: some View { InspectionWorkView(inspection: inspection, spaceID: spaceID, initialRoomNode: initialRoom) }
}
