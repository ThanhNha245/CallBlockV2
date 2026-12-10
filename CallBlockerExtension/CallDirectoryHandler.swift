import Foundation
import CallKit

class CallDirectoryHandler: CXCallDirectoryProvider {

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        let ranges = PhoneFilter.mergedSortedRanges()
        var addedCount: Int64 = 0

        for range in ranges {
            var number = range.lowerBound
            let upper = range.upperBound
            while number <= upper {
                context.addBlockingEntry(withNextSequentialPhoneNumber: number)
                addedCount += 1
                number += 1
            }
        }

        PhoneFilter.setLastExtensionSyncCount(addedCount)
        context.completeRequest()
    }
}
