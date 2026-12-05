import Foundation

enum AssetEditorTarget: Identifiable {
    case new
    case edit(Asset)

    var id: String {
        switch self {
        case .new: return "new-asset"
        case .edit(let asset): return asset.id
        }
    }

    var asset: Asset? {
        switch self {
        case .new: return nil
        case .edit(let asset): return asset
        }
    }
}

enum LiabilityEditorTarget: Identifiable {
    case new
    case edit(Liability)

    var id: String {
        switch self {
        case .new: return "new-liability"
        case .edit(let liability): return liability.id
        }
    }

    var liability: Liability? {
        switch self {
        case .new: return nil
        case .edit(let liability): return liability
        }
    }
}

enum ActivityEditorTarget: Identifiable {
    case new
    case edit(Activity)

    var id: String {
        switch self {
        case .new: return "new-activity"
        case .edit(let activity): return activity.id
        }
    }

    var activity: Activity? {
        switch self {
        case .new: return nil
        case .edit(let activity): return activity
        }
    }
}
