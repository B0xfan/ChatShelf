import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class AccountLookTests: XCTestCase {
    func testKindLabels() {
        XCTAssertEqual(AccountKind.personal.label, "Personal")
        XCTAssertEqual(AccountKind.business.label, "Business")
        XCTAssertEqual(AccountKind.allCases, [.personal, .business])
    }

    func testLetterBadgeIsAPlainW() {
        // A plain letter, never an official logo.
        XCTAssertEqual(AccountKind.personal.badgeLetter, "W")
        XCTAssertEqual(AccountKind.business.badgeLetter, "W")
    }

    func testOnlyWhatsAppPagesStayInTheWindow() {
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "https://web.whatsapp.com/")!))
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "https://web.whatsapp.com/send?phone=1")!))
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "blob:https://web.whatsapp.com/abc")!))
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "about:blank")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://example.com/")!))
        XCTAssertEqual(WebAddress.phoneDigits(" +506 8734-9268 "), "50687349268")
        XCTAssertEqual(WebAddress.phoneDigits("+1 (555) 010.2030"), "15550102030")
        XCTAssertNil(WebAddress.phoneDigits("8734 9268"))      // no country code: never guessed
        XCTAssertNil(WebAddress.phoneDigits("+506 8734 9268 Ana"))
        XCTAssertNil(WebAddress.phoneDigits("+123"))
        XCTAssertNil(WebAddress.phoneDigits("+５０６８７３４９２６８"))  // full-width digits are not ASCII
        XCTAssertEqual(WebAddress.chat(phone: "50687349268").absoluteString, "https://web.whatsapp.com/send?phone=50687349268")
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://web.whatsapp.com.evil.test/")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "http://web.whatsapp.com/")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://faq.whatsapp.com/")!))
    }

    func testChatLink() {
        let link = WebAddress.chatLink(URL(string: "chatshelf://chat?account=Playa%20Pages&phone=50687349268&text=Hola%0AHi%20%26%20bye&exp=5&sig=ab")!)
        XCTAssertEqual(link?.account, "Playa Pages")
        XCTAssertEqual(link?.phone, "50687349268")
        XCTAssertEqual(link?.text, "Hola\nHi & bye")
        XCTAssertEqual(link?.exp, 5)
        XCTAssertEqual(link?.sig, "ab")
        let form = WebAddress.chatLink(URL(string: "chatshelf://chat?account=Playa+Pages&phone=50687349268&text=Hola+Leo%2B1&exp=5&sig=ab")!)
        XCTAssertEqual(form?.account, "Playa Pages")
        XCTAssertEqual(form?.text, "Hola Leo+1")
        XCTAssertEqual(WebAddress.chatLink(URL(string: "chatshelf://chat?account=Playa%20Pages&phone=50687349268&text=%20&exp=5&sig=ab")!)?.text, " ")  // as signed
        XCTAssertEqual(WebAddress.chatLink(URL(string: "chatshelf://chat?account=Playa%20Pages&phone=50687349268&exp=5&sig=ab")!)?.text, "")
        for bad in ["chatshelf://chat?account=Playa%20Pages&phone=%2B50687349268&text=Hi&exp=5&sig=ab",   // + is not a digit
                    "chatshelf://chat?account=Playa%20Pages&phone=506%208734%209268&text=Hi&exp=5&sig=ab", // nor a space
                    "chatshelf://chat?account=Playa%20Pages&phone=123&text=Hi&exp=5&sig=ab",               // too short
                    "chatshelf://chat?phone=50687349268&text=Hi&exp=5&sig=ab",                             // no account
                    "chatshelf://chat?account=Playa%20Pages&phone=50687349268&text=Hi&exp=soon&sig=ab",    // no expiry
                    "chatshelf://send?account=Playa%20Pages&phone=50687349268&text=Hi&exp=5&sig=ab",
                    "https://chat?account=Playa%20Pages&phone=50687349268&text=Hi&exp=5&sig=ab",
                    "chatshelf://chat?account=Playa%20Pages&phone=50687349268&exp=5&sig=ab&text=" + String(repeating: "a", count: 2001)] {
            XCTAssertNil(WebAddress.chatLink(URL(string: bad)!), bad)
        }
    }

    /// The same key, lines and signature as test/chatshelf-link.test.mjs in Playa Pages, so both sides sign alike.
    func testChatLinkSignature() {
        let key = String(repeating: "0123456789abcdef", count: 4)
        XCTAssertEqual(WebAddress.linkSignature(key: key, account: "Playa Pages", phone: "50611112222", text: "Hola\nHi + bye ñ", exp: 1765000000),
                       "8ce82998f3d57f92195e0ecb15d588449d00fad13d045995f55ff3caf90aeb88")
        let now = Date(timeIntervalSince1970: 1765000000 - 600)
        func url(_ text: String, exp: Int = 1765000000, sig: String? = nil) -> URL {
            let sig = sig ?? WebAddress.linkSignature(key: key, account: "Playa Pages", phone: "50611112222", text: text, exp: exp)
            let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?")))!
            return URL(string: "chatshelf://chat?account=Playa%20Pages&phone=50611112222&text=\(encoded)&exp=\(exp)&sig=\(sig)")!
        }
        XCTAssertEqual(WebAddress.checkChatLink(url("Hola\nHi + bye ñ"), key: key, now: now), .signed(account: "Playa Pages", phone: "50611112222", text: "Hola\nHi + bye ñ"))
        XCTAssertEqual(WebAddress.checkChatLink(url("Hola"), key: nil, now: now), .unsigned)               // no key set yet
        XCTAssertEqual(WebAddress.checkChatLink(URL(string: "chatshelf://chat?account=Playa%20Pages&phone=50611112222&text=Hi")!, key: key, now: now), .unsigned)
        XCTAssertEqual(WebAddress.checkChatLink(url("Hola", sig: String(repeating: "0", count: 64)), key: key, now: now), .badSignature)
        XCTAssertEqual(WebAddress.checkChatLink(url("Hola"), key: String(repeating: "f", count: 64), now: now), .badSignature)   // another key
        XCTAssertEqual(WebAddress.checkChatLink(url("Hola"), key: key, now: Date(timeIntervalSince1970: 1765000001)), .expired)
        XCTAssertEqual(WebAddress.checkChatLink(url("Hola", exp: 1765000000 + 7200), key: key, now: now), .expired)        // too far out
        // The text changed after signing: the signature no longer fits.
        let changed = URL(string: url("Hola").absoluteString.replacingOccurrences(of: "text=Hola", with: "text=Adios"))!
        XCTAssertEqual(WebAddress.checkChatLink(changed, key: key, now: now), .badSignature)
    }
}
