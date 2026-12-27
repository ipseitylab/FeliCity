import Foundation

/// Exterior lettering has its own limited glyph set. Keep the original
/// inscription, the English line and the atlas inventory together.
enum FacadeNames {
    private typealias Caption = (zh: String, en: String)

    private static let captions: [Caption] = [
        // Monuments, museums and public gardens
        ("反法西斯纪念馆", "ANTI-FASCIST MEMORIAL HALL"),
        ("淞沪会战", "BATTLE OF SHANGHAI"),
        ("中国远征军", "CHINESE EXPEDITIONARY FORCE"),
        ("诺曼底登陆", "NORMANDY LANDINGS"),
        ("战后审判", "POSTWAR TRIALS"),
        ("无主位", "ALL SEATS EQUAL"),
        ("可拒酒 可离席", "FREE TO DECLINE A DRINK OR LEAVE"),
        ("和平", "PEACE"),
        ("一战劳工纪念碑", "WWI LABOUR MEMORIAL"),
        ("丝绸之路", "SILK ROAD"),
        ("嫦娥四号纪念馆", "CHANG-E 4 MEMORIAL"),
        ("阿波罗11号", "APOLLO 11"),
        ("巴黎 2015", "PARIS 2015"),
        ("蒙特利尔 1987", "MONTREAL 1987"),
        ("人类基因组计划 2003", "HGP 2003"),
        ("柏林", "BERLIN"),
        ("潮汐", "TIDE"),
        ("美术馆", "ART MUSEUM"),

        // Stadiums, concert arenas and resorts
        ("体育场", "ARENA"),
        ("主队", "HOME"),
        ("客队", "AWAY"),
        ("球员通道", "PLAYERS"),
        ("海湾体育馆", "HARBOUR"),
        ("明珠巨蛋体育馆", "PEARL DOME"),
        ("演出中", "LIVE"),
        ("度假村", "RESORT"),
        ("温泉", "SPA"),
        ("音乐厅", "MUSIC"),
        ("游艇会", "YACHT CLUB"),

        // Schools, faculties and hospital departments
        ("幼儿园", "NURSERY"),
        ("图书馆", "LIBRARY"),
        ("少儿图书馆", "KIDS LIBRARY"),
        ("青少年图书馆", "YOUTH LIBRARY"),
        ("小学部", "PRIMARY"),
        ("初中部", "JUNIOR"),
        ("高中部", "SENIOR"),
        ("小学", "PRIMARY SCHOOL"),
        ("初中", "JUNIOR HIGH"),
        ("高中", "SENIOR HIGH"),
        ("体育", "SPORT"),
        ("艺术", "ARTS"),
        ("01 艺术", "01 ARTS"),
        ("02 科学", "02 SCIENCE"),
        ("大学", "UNIVERSITY"),
        ("学生公寓", "RESIDENCE"),
        ("科学", "SCIENCES"),
        ("实验室", "LABORATORY"),
        ("实训工坊", "WORKSHOP"),
        ("工程", "ENGINEERING"),
        ("生命科学", "LIFE SCIENCE"),
        ("计算机", "COMPUTING"),
        ("设计", "DESIGN"),
        ("人文", "HUMANITIES"),
        ("城市规划", "PLANNING"),
        ("商学院", "BUSINESS"),
        ("剧院", "THEATRE"),
        ("住院部", "INPATIENT"),
        ("门诊", "CLINIC"),
        ("全科", "GENERAL"),
        ("急诊", "EMERGENCY"),
        ("心内科", "HEART"),
        ("儿科", "CHILDREN"),
        ("骨科", "ORTHO"),
        ("神经科", "NEURO"),
        ("肿瘤科", "ONCOLOGY"),
        ("产科", "MATERNITY"),
        ("外科", "SURGERY"),
        ("康复科", "REHAB"),

        // Stations, terminals and access roads
        ("地铁", "METRO"),
        ("A口", "A"),
        ("高铁", "HIGH SPEED RAIL"),
        ("01 高铁", "01 HSR"),
        ("02 高铁", "02 HSR"),
        ("出发", "DEPARTURES"),
        ("到达", "ARRIVALS"),
        ("出租车", "TAXI"),
        ("航空货运", "AIR CARGO"),
        ("机库", "HANGAR"),
        ("幸福航空", "FELICITY AIR"),
        ("停车", "P"),
        ("停车出入口", "P ENTRY-EXIT"),
        ("警务", "POLICE"),
        ("急救", "AMBULANCE"),
        ("货运", "FREIGHT"),
        ("出口", "OUT"),

        // Housing, retail and hospitality
        ("云栖里", "YUNQI COURT"),
        ("城际大厦", "INTERCITY TOWER"),
        ("中央广场", "CENTRAL PLAZA"),
        ("中央百货", "CENTRAL STORES"),
        ("中央酒店", "CENTRAL HOTEL"),
        ("花园咖啡", "GARDEN CAFE"),
        ("日生咖啡", "SUNRISE CAFE"),
        ("生鲜超市", "FRESH MARKET"),
        ("生活", "LIVING"),
        ("便利店", "MINI MART"),
        ("花店", "FLORIST"),
        ("书店", "BOOKS"),
        ("面包坊", "BAKERY"),
        ("茶室", "TEA ROOM"),
        ("西点", "PASTRY"),
        ("餐厅", "DINING"),
        ("24小时", "24H"),
        ("客栈", "INN"),
        ("中庭", "ATRIUM"),
        ("咖啡", "CAFE"),
        ("茶", "TEA"),
        ("花园", "GARDEN"),
        ("市场", "MARKET"),
        ("工作室", "STUDIO"),
        ("广场", "PLAZA"),

        // Workshops, factories, research and business premises
        ("中央厨房", "CENTRAL KITCHEN"),
        ("面包烘焙店", "BAKEHOUSE"),
        ("配餐店", "CATERING"),
        ("汽车修理厂", "AUTO REPAIR"),
        ("电动汽车工厂", "EV PLANT"),
        ("电动汽车展厅", "EV SHOWROOM"),
        ("手机工厂", "PHONE FACTORY"),
        ("手机专卖店", "PHONE SHOP"),
        ("谷物烘焙", "GRAIN BAKERY"),
        ("鲜味配餐", "FRESH MEALS"),
        ("伏特电动", "VOLT EV"),
        ("弧光汽车", "ARC AUTO"),
        ("像素", "PIXEL"),
        ("螺旋", "HELIX"),
        ("新星", "NOVA"),
        ("光阑", "IRIS"),
        ("存储", "MEM"),
        ("晶圆厂", "FAB"),
        ("航空", "AERO"),
        ("船坞", "DOCK"),
        ("轨道", "ORBIT"),
        ("星辰 01", "ASTRA 01"),
        ("云计算", "CLOUD"),
        ("公共政策", "CIVIC"),
        ("政务厅", "CIVIC HALL"),
        ("市政府", "CITY HALL"),
        ("财政局", "FINANCE BUREAU"),
        ("总检察院", "PROSECUTOR GENERAL"),
        ("检察院", "PROSECUTION OFFICE"),
        ("法院", "COURT"),
        ("法律援助", "LEGAL AID"),
        ("论坛", "FORUM"),
        ("数据", "DATA"),
        ("模型", "MODELS"),
        ("支付", "PAY"),
        ("图形处理器", "GPU"),
        ("人工智能实验室", "AI LAB"),
        ("芯片", "SILICON"),
        ("咨询", "ADVISORY"),
        ("互联网", "NET"),
        ("金融行情", "MARKETS"),
        ("录音棚", "AUDIO"),
        ("游戏厅", "ARCADE"),
        ("影院", "CINEMA")
    ]

    // Several older shop boards combine an English brand and Chinese trade.
    private static let aliases = [
        "P 出入": "停车出入口", "GRAIN 烘焙": "谷物烘焙", "FRESH 配餐": "鲜味配餐"
    ]

    private static let index: [String: Caption] = {
        var result = [String: Caption]()
        for caption in captions + numbered {
            result[caption.zh] = caption
            result[caption.en] = caption
        }
        for (source, title) in aliases { result[source] = result[title] }
        return result
    }()

    private static let numbered: [Caption] = [
        ("入口", "GATE"), ("登机口", "GATES"), ("大厅", "HALL"), ("售票", "TICKETS")
    ]

    /// Stable order matters for shared atlas indices and reproducible meshes.
    static let glyphs: String = {
        let titles = (captions + numbered).map(\.zh).joined() + aliases.keys.joined()
        return String(Set(titles.filter { !$0.isASCII }).sorted())
    }()

    private static func caption(_ source: String) -> Caption? {
        if let exact = index[source] { return exact }
        let parts = source.uppercased().split(whereSeparator: \.isWhitespace)
        if let name = index[parts.joined(separator: " ")] { return name }
        // Preserve gate numbers, including leading zeros, in both languages.
        if parts.count == 2, parts[1].allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }),
           let prefix = numbered.first(where: { $0.en == parts[0] || $0.zh == parts[0] }) {
            return (prefix.zh + " " + parts[1], prefix.en + " " + parts[1])
        }
        return nil
    }

    static func chinese(_ source: String) -> String {
        caption(source)?.zh ?? source
    }

    static func english(_ chinese: String) -> String {
        if let label = caption(chinese) { return label.en }
        // Building numbers, stand identifiers and scores have no language.
        // Romanise any unlisted name before restricting it to atlas glyphs.
        let latin = chinese.utf8.allSatisfy { $0 < 128 } ? chinese :
            chinese.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? chinese
        return latin.uppercased().filter { $0.isASCII && ($0.isUppercase || $0.isNumber || $0 == " " || $0 == "-") }
    }
}
