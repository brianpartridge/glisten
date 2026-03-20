//
//  GlistenTips.swift
//  Glisten
//

import SwiftUI
import TipKit

struct StartBrushingTip: Tip {
    @Parameter static var brushingEventCount: Int = 0

    var title: Text { Text("Start Your First Brush") }
    var message: Text? { Text("Tap to start a 2-minute brushing timer. A photo will appear as you brush!") }
    var image: Image? { Image(systemName: "sparkles") }

    var rules: [Rule] {
        #Rule(Self.$brushingEventCount) { $0 == 0 }
    }
}

struct AddMorePhotosTip: Tip {
    @Parameter static var brushingEventCount: Int = 0

    var title: Text { Text("Keep It Fresh") }
    var message: Text? { Text("Add more photos to your album in the Photos app for more variety.") }
    var image: Image? { Image(systemName: "photo.badge.plus") }

    var rules: [Rule] {
        #Rule(Self.$brushingEventCount) { $0 >= 10 }
    }
}

struct SetUpRemindersTip: Tip {
    @Parameter static var brushingEventCount: Int = 0
    @Parameter static var hasRemindersEnabled: Bool = false

    var title: Text { Text("Set Up Reminders") }
    var message: Text? { Text("Morning and evening reminders help build the brushing habit.") }
    var image: Image? { Image(systemName: "bell.badge") }

    var rules: [Rule] {
        #Rule(Self.$brushingEventCount) { $0 >= 2 }
        #Rule(Self.$hasRemindersEnabled) { $0 == false }
    }
}
