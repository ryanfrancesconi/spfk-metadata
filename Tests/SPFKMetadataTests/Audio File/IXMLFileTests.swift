// Copyright Ryan Francesconi. All Rights Reserved.

import AEXML
import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKBaseTesting
import SPFKMetadataBase
import SPFKMetadataC
import SPFKTesting
import Testing

@testable import SPFKMetadata

@Suite(.tags(.file))
final class IXMLFileTests: BinTestCase {
    @Test func parseFromWaveFile() async throws {
        let url = TestBundleResources.shared.ixml_chunk
        let file = WaveFileC(path: url.path)
        #expect(file.load())

        let ixmlString = try #require(file.iXML)
        _ = try IXMLMetadata(xml: ixmlString)
    }
}
