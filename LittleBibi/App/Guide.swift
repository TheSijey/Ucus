import Foundation

/// Hafta hafta rehber: ilk 12 hafta tek tek, sonrası ay ay.
/// Genel bilgidir; kaynaklar Guide.sources içinde. Metinler değişirse kaynağıyla karşılaştırın.
struct GuideTask: Identifiable {
    /// Schedule.items'taki bir anahtarsa takvimdeki kontrolle aynı işaret kullanılır.
    let key: String
    let text: String
    var id: String { key }

    init(_ key: String, _ text: String) {
        self.key = key
        self.text = text
    }
}

struct GuideStage: Identifiable {
    enum Start: Equatable {
        case day(Int)
        case month(Int)
    }

    let id: String
    let title: String
    let start: Start
    let baby: [String]
    let tasks: [GuideTask]
    let parents: [String]
    let ask: [String]

    var isWeek: Bool {
        if case .day(let d) = start { return d < 84 }
        return false
    }

    func startDate(birth: Date) -> Date {
        let cal = Calendar.current
        let day = cal.startOfDay(for: birth)
        switch start {
        case .day(let d): return cal.date(byAdding: .day, value: d, to: day) ?? day
        case .month(let m): return cal.date(byAdding: .month, value: m, to: day) ?? day
        }
    }
}

enum Guide {
    /// Bebeğin şu anki dönemi. Doğum tarihi ilerideyse nil.
    static func index(birth: Date, now: Date) -> Int? {
        stages.lastIndex { $0.startDate(birth: birth) <= now }
    }

    /// "23–29 Aralık" ya da "28 Aralık – 3 Ocak"; son dönem için başlangıç.
    static func rangeText(_ index: Int, birth: Date) -> String {
        let cal = Calendar.current
        let start = stages[index].startDate(birth: birth)
        guard index + 1 < stages.count,
              let end = cal.date(byAdding: .day, value: -1, to: stages[index + 1].startDate(birth: birth)) else {
            return "\(dayMonth.string(from: start)) ve sonrası"
        }
        if cal.component(.month, from: start) == cal.component(.month, from: end) {
            return "\(cal.component(.day, from: start))–\(dayMonth.string(from: end))"
        }
        return "\(dayMonth.string(from: start)) – \(dayMonth.string(from: end))"
    }

    private static let dayMonth: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM"
        return f
    }()

    static let babyUrgent = [
        "3 aydan küçükse 38 °C ve üstü ateş. Doktora sormadan ateş düşürücü vermeyin.",
        "3 aydan büyükse 38 °C üstünde doktorunuzu arayın, 39 °C ve üstünde beklemeyin.",
        "Nefes almakta zorlanıyor ya da morarıyor: 112.",
        "Uyandıramıyorsunuz, gevşek ya da hareketsiz.",
        "Art arda iki beslenmeyi reddediyor ya da çok zayıf emiyor.",
        "Fışkırır gibi, sarı ya da yeşil kusuyor.",
        "8 saattir hiç ıslak bez yok.",
        "Cildi ya da göz akı giderek sararıyor, ya da sarılık 2 haftayı geçti.",
        "Göbek çevresi kızarık, irinli, kötü kokulu ya da kanaması durmuyor.",
        "Başını çarptı ya da düştü.",
    ]

    static let motherUrgent = [
        "Saatte bir ya da daha fazla ped dolduran kanama, yumurtadan büyük pıhtı.",
        "38 °C ve üstü ateş, kötü kokulu akıntı.",
        "Geçmeyen ya da artan şiddetli baş ağrısı, görmede değişiklik, bayılma.",
        "Göğüs ağrısı, çarpıntı, nefes darlığı: 112.",
        "Bacakta, özellikle tek bacakta, şişlik, kızarıklık ya da ağrı.",
        "Yüzde ve ellerde aşırı şişme, geçmeyen şiddetli karın ağrısı.",
        "Kendine ya da bebeğe zarar verme düşüncesi: 112. Yanından ayrılmayın.",
    ]

    static let sources: [(title: String, url: String)] = [
        ("Sağlık Bakanlığı: Bebek, Çocuk, Ergen İzlem Protokolleri (2018)", "https://platform.who.int/docs/default-source/mca-documents/policy-documents/guideline/TUR-MN-62-02-GUIDELINE-2018-tur-Infant-Child-and-Adolescent-Follow-up-Protocols.PDF"),
        ("Amerikan Pediatri Akademisi: Güvenli uyku", "https://www.healthychildren.org/English/ages-stages/baby/sleep/pages/a-parents-guide-to-safe-sleep.aspx"),
        ("Amerikan Pediatri Akademisi: Karın üstü oyun", "https://healthychildren.org/English/ages-stages/baby/sleep/Pages/Back-to-Sleep-Tummy-to-Play.aspx"),
        ("Amerikan Pediatri Akademisi: 1. ay gelişimi", "https://www.healthychildren.org/english/ages-stages/baby/pages/developmental-milestones-1-month.aspx"),
        ("Amerikan Pediatri Akademisi: Göbek bakımı", "https://www.healthychildren.org/English/ages-stages/baby/bathing-skin-care/Pages/Umbilical-Cord-Care.aspx"),
        ("CDC: Gelişim basamakları (2–12 ay)", "https://www.cdc.gov/wic-guide/media/pdfs/FULL-LIST-CDC_LTSAE-Checklists2021_Eng_FNL2_508.pdf"),
        ("CDC: Anne için acil uyarı işaretleri", "https://www.cdc.gov/hearher/maternal-warning-signs/"),
        ("Raising Children Network: 1–2 ay gelişimi", "https://raisingchildren.net.au/newborns/development/development-tracker/1-2-months"),
        ("Raising Children Network: 2–12 ay uyku", "https://raisingchildren.net.au/babies/sleep/understanding-sleep/baby-sleep-2-12-months"),
        ("Mayo Clinic: Bebek hastalanınca ne zaman aranmalı", "https://www.mayoclinic.org/healthy-lifestyle/infant-and-toddler-health/in-depth/art-20047793"),
        ("Merck Manual: Doğumdan sonraki ilk günler", "https://www.merckmanuals.com/home/children-s-health-issues/care-of-newborns-and-infants/first-few-days-after-birth"),
        ("KidsHealth: 1. ay kontrolü", "https://kidshealth.org/en/parents/checkup-1mo.html"),
        ("NHS: Doğumdan sonraki ilk günler", "https://www.nhs.uk/pregnancy/labour-and-birth/after-the-birth/early-days/"),
        ("MedlinePlus: Bebekte ateş", "https://medlineplus.gov/ency/patientinstructions/000319.htm"),
        ("March of Dimes: Annelik hüznü", "https://www.marchofdimes.org/find-support/topics/postpartum/baby-blues-after-pregnancy"),
    ]

    static let stages: [GuideStage] = [
        GuideStage(
            id: "w1", title: "1. hafta", start: .day(0),
            baby: [
                "Günün 15–18 saatini uyuyarak geçirir.",
                "İlk günlerde biraz kilo verir. Çoğu bebek 1–2 haftada doğum kilosuna döner.",
                "20–30 cm uzağı net görür. En çok yüzünüze bakmayı sever.",
            ],
            tasks: [
                GuideTask("first-days", "Topuk kanı, işitme taraması, K vitamini ve Hepatit B aşısı yapıldı mı, hastaneden öğrenin."),
                GuideTask("g-w1-visit", "İlk hafta kontrolü için aile hekimine gidin (1.–10. gün arası)."),
                GuideTask("g-w1-vitd", "D vitaminine başlayın, her gün verin. Dozu aile hekiminiz söyler."),
                GuideTask("g-w1-sleep", "Uyku yerini hazırlayın: sırtüstü, sert ve düz yatak, içinde yastık, battaniye, oyuncak yok. Aynı odada, kendi yatağında."),
                GuideTask("g-w1-cord", "Göbeği temiz ve kuru tutun. Düşene kadar silerek temizleyin."),
                GuideTask("g-w1-car", "Arabada arkaya bakan ana kucağı kullanın. Kucakta taşımayın."),
            ],
            parents: [
                "Doğumdan 2–3 gün sonra başlayan ağlama ve duygu dalgalanması (annelik hüznü) çok yaygındır, genelde 2 hafta içinde geçer.",
                "Annenin de 2.–5. gün arasında kontrolü var.",
            ],
            ask: ["Emmek için uyanmıyor ya da emerken hemen uyuyakalıyor.", "Sarılık başladı."]
        ),
        GuideStage(
            id: "w2", title: "2. hafta", start: .day(7),
            baby: [
                "Göbek genelde 1–3 hafta arasında kuruyup düşer. Düşerken birkaç damla kan olağandır.",
                "Günde 8–12 kez beslenir, gece dahil.",
                "Çoğu bebek bu hafta doğum kilosuna ulaşır.",
            ],
            tasks: [
                GuideTask("check-15d", "15. gün kontrolüne gidin (11.–29. gün arası)."),
                GuideTask("g-w2-weight", "Kontrolde tartılınca kiloyu Gelişim bölümüne girin."),
                GuideTask("g-w2-tummy", "Uyanıkken ve siz başındayken karın üstü oyun: günde 2–3 kez, 3–5 dakika."),
                GuideTask("g-w2-wake", "İlk iki haftada 4 saatten uzun uyursa beslemek için uyandırın."),
            ],
            parents: [
                "Annenin 13.–17. gün kontrolünü unutmayın.",
                "Nöbeti bölüşün: anne uyurken bez, gaz ve kucak babada olabilir.",
            ],
            ask: ["Doğum kilosuna dönmedi.", "Sarılık 2 haftayı geçti."]
        ),
        GuideStage(
            id: "w3", title: "3. hafta", start: .day(14),
            baby: [
                "Ağlama artmaya başlayabilir. Kolik genelde 3.–6. haftada başlar, 3.–4. ayda geçer.",
                "Kol hareketleri titrek ve ani, eller yumruk halindedir. Bu yaşta olağandır.",
                "Annesinin sütünün kokusunu tanır.",
            ],
            tasks: [
                GuideTask("check-15d", "15. gün kontrolü yapılmadıysa bu hafta gidin."),
                GuideTask("g-w3-cord", "Göbek 3 haftadan sonra hâlâ düşmediyse doktora gösterin."),
                GuideTask("g-w3-plan", "Ağlama krizi için planınız olsun: kim devralacak, kimi arayacaksınız."),
            ],
            parents: [
                "Bunalırsanız bebeği güvenle yatağına bırakıp birkaç dakika nefes alın. Bebeği asla sallamayın.",
                "Hüzün 2 haftayı geçtiyse doktora söyleyin. Babalarda da depresyon görülebilir.",
            ],
            ask: ["Günde 3 saatten uzun, susturulamayan ağlama.", "Hüzün geçmiyor, bebekle ilgilenmek zor geliyor."]
        ),
        GuideStage(
            id: "w4", title: "4. hafta", start: .day(21),
            baby: [
                "Karın üstü yatarken başını bir yandan öbür yana çevirir.",
                "Siyah-beyaz ve zıt renkli desenlere bakar. Gözleri ara sıra kayabilir.",
                "Tanıdık seslere döner, yüksek sese irkilir.",
            ],
            tasks: [
                GuideTask("g-w4-hearing", "İşitme taraması tamamlanmış olmalı. Yapılmadıysa ya da tekrar istendiyse gidin."),
                GuideTask("g-w4-talk", "Yüzünüzü 20–30 cm yaklaştırıp konuşun, şarkı söyleyin."),
                GuideTask("g-w4-book", "41. gün kontrolü için randevu alın (30.–59. gün arası)."),
            ],
            parents: ["Başını her iki yana da çevirsin diye yatış yönünü ara ara değiştirin."],
            ask: ["Yüksek sese hiç tepki vermiyor.", "Kollarından ya da bacaklarından birini hiç oynatmıyor."]
        ),
        GuideStage(
            id: "w5", title: "5. hafta", start: .day(28),
            baby: [
                "Göz teması uzar, ilk gerçek gülümseme yaklaşır.",
                "Günde yaklaşık 6 ıslak bez beklenir.",
                "Ağlama ve huzursuzluk artıyor olabilir, bu dönemin parçasıdır.",
            ],
            tasks: [
                GuideTask("g-w5-hip", "Ailede kalça çıkığı varsa ya da bebek ters geldiyse doktora söyleyin, kalça ultrasonu gerekebilir."),
                GuideTask("g-w5-swaddle", "Bacakları düz ve sıkı kundaklamayın. Kalçalar serbestçe oynasın."),
                GuideTask("g-w5-growth", "1. ay kilo, boy ve baş çevresini Gelişim'e girin."),
            ],
            parents: ["Gelen yardımı kabul edin. Yemek ve ev işi için destek istemek ayıp değil."],
            ask: ["Yüze hiç bakmıyor, ışığa tepki vermiyor."]
        ),
        GuideStage(
            id: "w6", title: "6. hafta", start: .day(35),
            baby: [
                "Ağlama çoğu bebekte 6.–8. haftada en yüksek noktasına çıkar, sonra azalır.",
                "Size gülümsemeye başlar.",
                "6.–8. haftalarda büyüme atağı olabilir, daha sık acıkır.",
                "Yalnız anne sütü alan bebek birkaç gün kaka yapmayabilir.",
            ],
            tasks: [
                GuideTask("check-41d", "41. gün kontrolüne gidin. Kalça çıkığı taraması bu kontrolde yapılır."),
                GuideTask("g-w6-mother", "Annenin 30.–42. gün kontrolünü yaptırın."),
                GuideTask("g-w6-ask", "Biriken soruları Sorular bölümüne yazın, muayene modunda sorun."),
            ],
            parents: [
                "Doğum sonrası kanama genelde 6–8 haftada biter.",
                "Spora ve ağır kaldırmaya dönmeden önce doktora danışın.",
            ],
            ask: ["Kanama azalmışken yeniden arttı.", "Kakası sert, karnı şiş ya da huzursuz."]
        ),
        GuideStage(
            id: "w7", title: "7. hafta", start: .day(42),
            baby: [
                "Yaklaşık 45 cm uzağı görür, hareket eden nesneyi gözüyle izler.",
                "\"Aa\", \"oo\" gibi sesler çıkarmaya başlar.",
                "Elleri zamanının yarısında açıktır.",
            ],
            tasks: [
                GuideTask("g-w7-tummy", "Karın üstü oyunu günde toplam 15–30 dakikaya çıkarın, kısa kısa."),
                GuideTask("g-w7-voice", "Ses çıkarınca karşılık verin, sıranızı bekler gibi sohbet edin."),
                GuideTask("g-w7-read", "Her gün birkaç dakika kitap okuyun ya da masal anlatın."),
            ],
            parents: ["İkiniz de nasılsınız? İki haftadan uzun süren isteksizlik, kaygı ya da bebek uyurken bile uyuyamama varsa yardım isteyin."],
            ask: ["Sese dönmüyor ya da irkilmiyor."]
        ),
        GuideStage(
            id: "w8", title: "8. hafta", start: .day(49),
            baby: [
                "Yüzünüzü ve sesinizi tanır, kucağınızda sakinleşir.",
                "Karın üstünde başını kaldırır.",
            ],
            tasks: [
                GuideTask("g-w8-book", "2. ay aşıları için randevu alın (60.–89. gün arası)."),
                GuideTask("g-w8-vaccine", "Aşıdan sonra ateş çıkarsa ne yapacağınızı aşıyı yapacak ekibe önceden sorun."),
            ],
            parents: ["Gündüz perdeleri açın, gece ışığı ve sesi kısın. Gece-gündüz farkını böyle öğrenir."],
            ask: ["Hâlâ hiç gülümsemiyor.", "Gözleriyle sizi izlemiyor."]
        ),
        GuideStage(
            id: "w9", title: "9. hafta", start: .day(56),
            baby: [
                "2. ayda çoğu bebek: siz gülümseyince güler, konuşunca sakinleşir, ağlama dışında sesler çıkarır.",
                "Karın üstünde başını tutar, ellerini kısa süre açar, oyuncağa birkaç saniye bakar.",
            ],
            tasks: [
                GuideTask("m2", "2. ay kontrolü ve aşıları: BCG, karma aşı, zatürre (KPA)."),
                GuideTask("g-w9-growth", "2. ay ölçümlerini Gelişim'e girin."),
            ],
            parents: ["Aşı günü sakin geçsin, bol kucak ve emzirme iyi gelir."],
            ask: ["2. ay becerilerinden birini yapmıyor ya da yaptığını bıraktı."]
        ),
        GuideStage(
            id: "w10", title: "10. hafta", start: .day(63),
            baby: [
                "Günde toplam 14–17 saat uyur. Bazı bebekler gece 4–5 saat kesintisiz uyumaya başlar.",
                "Ağlama azalmaya başlayabilir.",
            ],
            tasks: [
                GuideTask("g-w10-routine", "Kısa bir uyku düzeni kurun: loş ışık, alt değiştirme, ninni."),
                GuideTask("g-w10-drowsy", "Ara sıra tam uyumadan, uykulu haldeyken yatağına bırakmayı deneyin."),
            ],
            parents: ["Gece uyanmaları bu yaşta normaldir, küçük midesi sık beslenmek ister."],
            ask: ["Her zamankinden çok uyuyor ve beslenmek istemiyor."]
        ),
        GuideStage(
            id: "w11", title: "11. hafta", start: .day(70),
            baby: [
                "Ellerini keşfeder, izler, ağzına götürür.",
                "Eline verilen çıngırağı kısa süre tutar.",
            ],
            tasks: [
                GuideTask("g-w11-toy", "Parlak bir oyuncağı yavaşça sağa sola, yukarı aşağı gezdirin."),
                GuideTask("g-w11-seat", "Ana kucağı ve salıncakta geçen süreyi kısa tutun, yerde oynasın."),
            ],
            parents: ["Ana kucağında ya da salıncakta uyuyakalırsa düz yatağına alın."],
            ask: []
        ),
        GuideStage(
            id: "w12", title: "12. hafta", start: .day(77),
            baby: [
                "Kolik ve yoğun ağlama 12.–16. haftalarda belirgin azalır.",
                "Sesiniz ile yüzünüzü birleştirir, heyecanlanınca kol ve bacaklarını oynatır.",
            ],
            tasks: [
                GuideTask("g-w12-book", "3. ay kontrolü için randevu alın (90.–115. gün arası)."),
                GuideTask("g-w12-high", "Yatak, koltuk ve alt değiştirme masasında bir an bile yalnız bırakmayın. Dönmesi yakındır."),
            ],
            parents: ["İlk üç ayı geride bırakıyorsunuz. En zor dönem buydu."],
            ask: ["Yüzünüzü izlemiyor ya da ağlama dışında ses çıkarmıyor."]
        ),
        GuideStage(
            id: "m3", title: "3 aylık", start: .day(84),
            baby: [
                "Karın üstünde dirseklerine dayanıp başını ve göğsünü kaldırır.",
                "Günde 12–15 saat uyur, en uzun uykusu geceye kaymaya başlar.",
                "Ellerini birleştirir, parmaklarıyla oynar.",
            ],
            tasks: [
                GuideTask("m3", "3. ay kontrolüne gidin."),
                GuideTask("g-m3-swaddle", "Dönmeye çalıştığı an kundağı tamamen bırakın."),
                GuideTask("g-m3-routine", "Uyku ve beslenme saatlerinde düzen oturtmaya başlayın."),
            ],
            parents: ["Doğum sonrası depresyon ilk yıl içinde herhangi bir zamanda başlayabilir. Belirtileri konuşmaya devam edin."],
            ask: ["Başını hiç tutamıyor."]
        ),
        GuideStage(
            id: "m4", title: "4 aylık", start: .month(4),
            baby: [
                "Destekle otururken başını dik tutar.",
                "Kıkırdar, dikkatinizi çekmek için gülümser, konuşunca ses verir.",
                "Oyuncağa kolunu savurur, ellerini ağzına götürür.",
            ],
            tasks: [
                GuideTask("m4", "4. ay kontrolü ve aşıları: karma aşı 2. doz, KPA 2. doz."),
                GuideTask("g-m4-iron", "Demir damlasını aile hekiminize sorun, genelde bu ay başlanır."),
                GuideTask("g-m4-food", "Ek gıda için erken. Anne sütü ya da mama dışında su dahil bir şey vermeyin."),
            ],
            parents: ["Uyku düzeni bu aylarda bozulabilir, geçicidir. Aynı akşam düzenini sürdürün."],
            ask: ["Başını tutamıyor, sese dönmüyor, eşyayı ağzına götürmüyor."]
        ),
        GuideStage(
            id: "m5", title: "5 aylık", start: .month(5),
            baby: [
                "Karından sırta dönebilir, uzanıp yakalar.",
                "Ayaklarıyla oynar, tanıdıklarını yabancılardan ayırmaya başlar.",
            ],
            tasks: [
                GuideTask("g-m5-chair", "Ek gıda hazırlığı: dik oturacağı mama sandalyesi, küçük kaşık."),
                GuideTask("g-m5-floor", "Yerdeki küçük parçaları, kordonları ve sıcak içecekleri uzaklaştırın."),
            ],
            parents: ["Kendi başına iki yöne de dönebiliyorsa uykuda çevirmeniz gerekmez. Siz yine sırtüstü yatırın."],
            ask: ["Uzanıp tutmaya çalışmıyor."]
        ),
        GuideStage(
            id: "m6", title: "6 aylık", start: .month(6),
            baby: [
                "Güler, aynada kendine bakar, sizinle sırayla ses çıkarır.",
                "Ellerine dayanarak oturur, istediği oyuncağa uzanır.",
                "İlk diş bu aylarda çıkabilir.",
            ],
            tasks: [
                GuideTask("m6", "6. ay kontrolü ve aşıları: karma aşı 3. doz, ağızdan çocuk felci (OPA)."),
                GuideTask("g-m6-solid", "Ek gıdaya bir çay kaşığıyla başlayın: yoğurt, sebze ya da meyve püresi."),
                GuideTask("g-m6-three", "Her yeni besin arasında en az 3 gün bekleyin."),
                GuideTask("g-m6-honey", "1 yaşına kadar bal vermeyin. Tuz, şeker, çay ve hazır meyve suyu da yok."),
                GuideTask("g-m6-teeth", "Diş çıkınca gece uyutmadan önce ıslak gazlı bezle silin."),
            ],
            parents: ["Anne sütü ya da mama hâlâ ana besindir. Ek gıda onun yanına eklenir."],
            ask: ["Hiç ses çıkarmıyor ya da gülmüyor.", "Yeni bir besinden sonra döküntü ya da kusma oldu."]
        ),
        GuideStage(
            id: "m7", title: "7–8 aylık", start: .month(7),
            baby: [
                "Desteksiz oturmaya başlar, sürünebilir ya da emekleyebilir.",
                "\"Ba-ba\", \"ma-ma\" gibi heceleri tekrarlar.",
                "Siz odadan çıkınca huzursuz olabilir.",
            ],
            tasks: [
                GuideTask("g-m7-home", "Evi onun boyundan gezin: priz koruyucu, merdiven kapısı, devrilebilecek eşyayı sabitleme."),
                GuideTask("g-m7-choke", "Bütün üzüm, kuruyemiş ve sert parçaları vermeyin, boğulma riski vardır."),
                GuideTask("g-m7-firstaid", "Bebekte boğulma ilk yardımını öğrenin, bir kursa katılın."),
            ],
            parents: ["2 yaşından önce ekran önerilmez."],
            ask: ["Desteksiz oturamıyor ya da bir tarafını daha az kullanıyor."]
        ),
        GuideStage(
            id: "m9", title: "9 aylık", start: .month(9),
            baby: [
                "Kendi başına oturur, adını duyunca bakar.",
                "Ce-ee oyununa güler, düşen oyuncağı arar.",
                "Eşyayı bir elinden diğerine geçirir.",
            ],
            tasks: [
                GuideTask("m9", "9. ay kontrolü. KKK ek dozu uygulanacak mı, aile hekiminize sorun."),
                GuideTask("g-m9-blood", "Kansızlık için kan testini sorun, 9. ay kontrolünde bakılır."),
                GuideTask("g-m9-finger", "Yumuşak parmak yiyecekleri ve bardaktan birkaç yudum su deneyin."),
            ],
            parents: ["Yabancıdan çekinmesi ve size yapışması bu yaşın gereğidir."],
            ask: ["Adına bakmıyor, hece çıkarmıyor, desteksiz oturamıyor."]
        ),
        GuideStage(
            id: "m10", title: "10–11 aylık", start: .month(10),
            baby: [
                "Tutunup ayağa kalkar, eşyalara tutunarak yan yan yürüyebilir.",
                "Baş ve işaret parmağıyla küçük şeyleri alır.",
                "\"Hayır\"ı anlamaya başlar.",
            ],
            tasks: [
                GuideTask("g-m10-lock", "İlaç ve temizlik malzemelerini kilitli ve yüksek yere koyun."),
                GuideTask("g-m10-family", "Aile sofrasına oturtun, ezilmiş ve küçük parçalı yemekler verin."),
            ],
            parents: ["Zehirlenme şüphesinde kusturmaya çalışmadan 114'ü (Zehir Danışma) ya da 112'yi arayın."],
            ask: ["Tutunarak ayağa kalkmaya çalışmıyor."]
        ),
        GuideStage(
            id: "m12", title: "12 aylık", start: .month(12),
            baby: [
                "El sallar, \"anne\" ya da \"baba\" der.",
                "Saklanan oyuncağı bulur, eşyayı kutuya koyar.",
                "Tutunarak yürür, siz tutunca bardaktan içer.",
            ],
            tasks: [
                GuideTask("m12", "12. ay kontrolü ve aşıları: KPA pekiştirme, KKK 1. doz, suçiçeği."),
                GuideTask("g-m12-vitd", "D vitamini ve demire devam edilecek mi, aile hekiminize sorun."),
                GuideTask("g-m12-brush", "Küçük bir diş fırçasıyla fırçalamaya başlayın."),
                GuideTask("g-m12-pacifier", "Emzik kullanıyorsa bırakmaya başlayın."),
                GuideTask("g-m12-car", "Araba koltuğu 2 yaşına kadar arkaya baksın."),
            ],
            parents: ["Bir yılı tamamladınız. Bal artık verilebilir.", "Emzirme 2 yaşına ve sonrasına kadar sürebilir."],
            ask: ["El sallama ve işaret gibi hareketler yok.", "Öğrendiği bir beceriyi bıraktı."]
        ),
    ]
}
