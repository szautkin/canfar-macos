// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

final class VerbinalKitSmokeTests: XCTestCase {
    func testPackageVersionIsAVersionNumber() {
        XCTAssertNotNil(VerbinalKit.version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression), VerbinalKit.version)
    }
}
