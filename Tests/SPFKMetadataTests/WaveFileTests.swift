// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKTesting
import Testing

@testable import SPFKMetadata
@testable import SPFKMetadataC

@Suite
class WaveFileTests: BinTestCase {
    @Test func parseInfo() async throws {
        let url = TestBundleResources.shared.wav_bext_v2
        let file = WaveFileC(path: url.path)
        #expect(file.load())
        #expect(file.bextDescriptionC != nil)
        #expect(file.bextDescription != nil)

        #expect(file[info: .product] == "This Is Spinal Tap")
        #expect(file[info: .artist] == "Spinal Tap")
        #expect(
            file[info: .comment]
                == "And oh how they danced. The little children of Stonehenge.Beneath the haunted moon.For fear that daybreak might come too soon."
        )
        #expect(file[info: .editedBy] == "SPFKMetadata")
        #expect(file[info: .title] == "Stonehenge")
        #expect(file[info: .bpm] == "666")
    }

    /// An INFO field set empty is removed.
    @Test func clearAllInfoAndID3Tags() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.wav_bext_v2)

        // Confirm the file starts with known metadata
        let initial = WaveFileC(path: tmpfile.path)
        #expect(initial.load())
        #expect(initial[info: .title] == "Stonehenge")
        #expect(initial[info: .artist] == "Spinal Tap")
        #expect(initial[info: .bpm] == "666")

        let file = WaveFileC(path: tmpfile.path)
        for key in initial.infoDictionary.allKeys { file.infoDictionary[key] = "" }
        file.markersNeedsSave = false
        file.artworkNeedsSave = false
        #expect(file.save())

        // All INFO fields must be gone
        let reloaded = WaveFileC(path: tmpfile.path)
        #expect(reloaded.load())
        #expect(reloaded[info: .title] == nil)
        #expect(reloaded[info: .artist] == nil)
        #expect(reloaded[info: .bpm] == nil)
    }

    /// A save writes the INFO fields it names and leaves every other one.
    @Test func partialInfoUpdateKeepsOtherKeys() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.wav_bext_v2)

        // Confirm multiple fields exist
        let initial = WaveFileC(path: tmpfile.path)
        #expect(initial.load())
        #expect(initial[info: .title] == "Stonehenge")
        #expect(initial[info: .bpm] == "666")

        let file = WaveFileC(path: tmpfile.path)
        file[info: .bpm] = "777"
        file.markersNeedsSave = false
        file.artworkNeedsSave = false
        #expect(file.save())

        let reloaded = WaveFileC(path: tmpfile.path)
        #expect(reloaded.load())
        #expect(reloaded[info: .bpm] == "777")
        #expect(reloaded[info: .title] == "Stonehenge")
        #expect(reloaded[info: .artist] == "Spinal Tap")
    }

    @Test func writeInfo() async throws {
        deleteBinOnExit = true
        let tmpfile = try copyToBin(url: TestBundleResources.shared.wav_bext_v2)

        let file = WaveFileC(path: tmpfile.path)
        #expect(file.load())
        file[info: .bpm] = "667"
        file[info: .numColors] = "256"

        file.save()

        let newFile = WaveFileC(path: tmpfile.path)
        #expect(newFile.load())

        #expect(newFile[info: .bpm] == "667")
        #expect(newFile[info: .numColors] == "256")
    }

    /// Unicode characters in WAV INFO tags must survive a complete save/load round-trip.
    /// TagLib uses UTF-8 for INFO tags in modern versions - this confirms non-ASCII content
    /// (CJK, accented Latin, emoji) is not corrupted or lost.
    @Test func unicodeINFOTagRoundTrip() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_wav)

        let file = WaveFileC(path: tmpfile.path)
        file[info: .title] = "テスト曲 Ölé 🎵"
        file[info: .artist] = "Ärτιst"
        file.markersNeedsSave = false
        file.artworkNeedsSave = false
        #expect(file.save())

        let reloaded = WaveFileC(path: tmpfile.path)
        #expect(reloaded.load())
        #expect(reloaded[info: .title] == "テスト曲 Ölé 🎵")
        #expect(reloaded[info: .artist] == "Ärτιst")
    }

    @Test func chunks() async throws {
        deleteBinOnExit = true

        let url = try copyToBin(url: TestBundleResources.shared.ixml_chunk)
        let file = WaveFileC(path: url.path)
        file.load()

        file[info: .title] = "an info title"
        file[info: .lightness] = "Lightness"
        file[info: .numColors] = "256"

        file.id3Properties["TITLE"] = "an id3 title"
        file.id3Properties["REMIXER"] = "an id3 remixer"

        file.iXML =
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?><BWFXML><IXML_VERSION>1.4</IXML_VERSION><PROJECT>a new project</PROJECT></BWFXML>"
        file.bextDescriptionC?.sequenceDescription = "a new bext description"
        file.markers = (file.markers ?? []) + [
            AudioMarker(name: "new marker", time: 0, sampleRate: 44100, markerID: 0),
        ]

        if let picture = TagPictureRef(
            url: TestBundleResources.shared.sharksandwich,
            pictureDescription: "new picture",
            pictureType: "jpeg"
        ) {
            file.tagPicture = TagPicture(picture: picture)
        }

        file.save()

        let updated = WaveFileC(path: url.path)
        updated.load()
    }
}
