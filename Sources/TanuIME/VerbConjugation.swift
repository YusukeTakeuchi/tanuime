import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary

enum VerbConjugation: String {
    case godan = "五段活用"
    case ichidan = "一段活用"

    // Connection IDs from azooKey's JapaneseConjugationBuilder. Identical endings
    // can have different connections (e.g. conditional and imperative).
    private typealias Form = (suffix: String, cid: Int)
    private static let ichidanForms: [Form] = [
        ("る", 619), ("れ", 617), ("りゃ", 618), ("ん", 620), ("よ", 621),
        ("", 622), ("ろ", 623), ("よ", 624), ("", 625)
    ]
    private static let godanForms: [Character: [Form]] = [
        "う": [("う", 817), ("え", 814), ("お", 820), ("わ", 823), ("え", 826), ("っ", 829), ("い", 832)],
        "く": [("く", 679), ("け", 675), ("きゃ", 677), ("こ", 681), ("か", 683), ("け", 685), ("い", 687), ("き", 689)],
        "ぐ": [("ぐ", 723), ("げ", 721), ("ぎゃ", 722), ("ご", 724), ("が", 725), ("げ", 726), ("い", 727), ("ぎ", 728)],
        "す": [("す", 731), ("せ", 729), ("しゃ", 730), ("そ", 732), ("さ", 733), ("せ", 734), ("し", 735)],
        "つ": [("つ", 738), ("て", 736), ("ちゃ", 737), ("と", 739), ("た", 740), ("て", 741), ("っ", 742), ("ち", 743)],
        "ぬ": [("ぬ", 746), ("ね", 744), ("にゃ", 745), ("の", 747), ("な", 748), ("ね", 749), ("ん", 750), ("に", 751)],
        "ぶ": [("ぶ", 754), ("べ", 752), ("びゃ", 753), ("ぼ", 755), ("ば", 756), ("べ", 757), ("ん", 758), ("び", 759)],
        "む": [("む", 762), ("め", 760), ("みゃ", 761), ("も", 763), ("ま", 764), ("め", 765), ("ん", 766), ("み", 767)],
        "る": [("る", 772), ("れ", 768), ("りゃ", 770), ("ん", 774), ("", 776), ("ろ", 778),
              ("ら", 780), ("ん", 782), ("れ", 784), ("っ", 786), ("り", 788)]
    ]

    func entries(word: String, ruby: String) throws -> [DicdataElement] {
        let stem = word.dropLast()
        let reading = ruby.dropLast()
        guard !stem.isEmpty, !reading.isEmpty, let last = word.last,
              let ending = String(last).applyingTransform(.hiraganaToKatakana, reverse: true)?.first,
              String(last).applyingTransform(.hiraganaToKatakana, reverse: false)?.first == ruby.last
        else { throw ConfigError.invalid }

        let forms: [Form]
        switch self {
        case .ichidan:
            guard ending == "る" else { throw ConfigError.invalid }
            forms = Self.ichidanForms
        case .godan:
            guard let regular = Self.godanForms[ending] else { throw ConfigError.invalid }
            if ending == "く", stem.hasSuffix("行"), reading.hasSuffix("イ") {
                forms = [("く", 695), ("け", 691), ("きゃ", 693), ("こ", 697), ("か", 699), ("け", 701), ("っ", 703), ("き", 705)]
            } else if ending == "う", ["問", "請", "乞"].contains(stem) {
                forms = [("う", 802), ("え", 800), ("お", 804), ("わ", 806), ("え", 808), ("う", 810), ("い", 812)]
            } else {
                forms = regular
            }
        }
        return forms.map { suffix, cid in
            let kana = suffix.applyingTransform(.hiraganaToKatakana, reverse: false) ?? suffix
            return DicdataElement(word: String(stem) + (last == ending ? suffix : kana),
                                  ruby: String(reading) + kana, cid: cid, mid: MIDData.一般.mid, value: -5)
        }
    }
}
