import CoreLocation
import Foundation

/// GPX 1.1 importer & exporter supporting `<wpt>`, `<rtept>`, and `<trkpt>`.
final class GPXParser: NSObject, XMLParserDelegate {
    private var parsedPoints: [GeoPoint] = []
    private var currentLat: Double?
    private var currentLon: Double?
    private var currentName: String = ""
    private var insideNameElement = false

    static func parse(data: Data) -> [GeoPoint] {
        let delegate = GPXParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.parsedPoints
    }

    static func exportGPX(points: [GeoPoint], routeName: String = "S2C Go Route") -> String {
        let iso = ISO8601DateFormatter().string(from: Date())
        let escapedName = routeName
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="S2C Go" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>\(escapedName)</name>
            <time>\(iso)</time>
          </metadata>
          <trk>
            <name>\(escapedName)</name>
            <trkseg>
        """
        for pt in points {
            xml += "\n      <trkpt lat=\"\(String(format: "%.7f", pt.latitude))\" lon=\"\(String(format: "%.7f", pt.longitude))\"></trkpt>"
        }
        xml += """

            </trkseg>
          </trk>
        </gpx>
        """
        return xml
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        if tag == "trkpt" || tag == "rtept" || tag == "wpt" {
            if let latStr = attributeDict["lat"], let lonStr = attributeDict["lon"],
               let lat = Double(latStr), let lon = Double(lonStr) {
                currentLat = lat
                currentLon = lon
                currentName = ""
            }
        } else if tag == "name" {
            insideNameElement = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideNameElement {
            currentName += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.lowercased()
        if tag == "name" {
            insideNameElement = false
        } else if tag == "trkpt" || tag == "rtept" || tag == "wpt" {
            if let lat = currentLat, let lon = currentLon {
                let trimmed = currentName.trimmingCharacters(in: .whitespacesAndNewlines)
                parsedPoints.append(GeoPoint(latitude: lat, longitude: lon, name: trimmed.isEmpty ? nil : trimmed))
            }
            currentLat = nil
            currentLon = nil
            currentName = ""
        }
    }
}
