# Harbor Playback Engine Migration & Player Customization

تبدأ المرحلة من `bb0d721` على `feature/performance-settings-overhaul`. التزام التنفيذ `2eb3696`. بقي الحد الأدنى iOS 16 وبقي MobileVLCKit من السلسلة الموجودة في Podfile. لم تغيّر المرحلة إعدادات البناء السريع أو الكامل.

## قرار المحرك

| الخيار | نتيجة المراجعة |
| --- | --- |
| KSPlayer 5.6.2 | يعلن ملف Swift Package استخدام Swift Tools 6.2 وحد iOS 13، إلا أن XCFramework العامة تحتوي شرائح لمحاكي iOS ‏arm64/x86_64 وشريحتي macOS وtvOS. لا توجد شريحة iOS للجهاز. يعتمد العرض المتكامل كذلك على FFmpegKit 9.0.2 وما يتبعه من XCFrameworks. إصدار Xcode 26.3 وحده لا يحل نقص الشريحة. [الحزمة](https://raw.githubusercontent.com/kingslay/KSPlayer/5.6.2/Package.swift) · [الشرائح](https://raw.githubusercontent.com/kingslay/KSPlayer/5.6.2/Sources/KSPlayer.xcframework/Info.plist) · [الاعتمادات](https://raw.githubusercontent.com/kingslay/FFmpegKit/9.0.2/Package.swift) |
| KSPlayer 2.3.4 | تنظيم قديم من المصدر يعتمد على FFmpegKit 6.1.3 أو أحدث ضمن الإصدار الرئيسي، بترخيص GPL-3.0. لم نجد ملف LICENSE يحدد ترخيص Harbor في الشجرة المحلية. لم نعتمد هذا الإصدار أو نتبنَّ شروط إصدار مدفوع. [الحزمة](https://raw.githubusercontent.com/kingslay/KSPlayer/2.3.4/Package.swift) · [الترخيص](https://raw.githubusercontent.com/kingslay/KSPlayer/2.3.4/LICENSE) · [خيارات المطوّر](https://github.com/kingslay/KSPlayer#license) |
| MobileVLCKit | ينفذ PlaybackEngine الحالي. أبقينا المحرك والاعتمادات حتى يثبت بديل عامل على iPhone والمحاكي. [ترويسات VLCKit 3.6](https://raw.githubusercontent.com/videolan/vlckit/3.6.0/Headers/Public/VLCMediaPlayer.h) |
| AVPlayer وAVKit | بديل مقترح للمصادر التي يعمل معها مشغّل Apple. يمكن دمجه مع سطح AVPlayerLayer وعناصر SwiftUI الحالية، وفحص أول إطار عبر isReadyForDisplay وإضافة PiP للمسار المتوافق. يلزم إبقاء VLC إلى أن تجتاز وسائط MKV وDASH ومسارات الصوت والترجمة وسياسة الترويسات فحوص التكافؤ. [AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer) · [أول إطار](https://developer.apple.com/documentation/avfoundation/avplayerlayer/isreadyfordisplay) · [Picture in Picture](https://developer.apple.com/documentation/avkit/adopting-picture-in-picture-in-a-standard-player) |

لم ننتج أرشيفي IPA متقابلين لقياس الحجم أو بصمة الذاكرة لمحركين. قائمة حزم FFmpegKit تبين نطاق الاعتمادات فقط.

## التشغيل والواجهة

- PlaybackEngine عقد SwiftUI مشترك. يعزل اختيار المحرك عند نقطة إنشاء المشغّل، ويستعمل PlayerHostView سطحًا لا يبدأ تحميل الوسيط قبل اتصاله بنافذة وبأبعاد مرئية. ينتظر القياس عداد الصور المعروضة في VLC مع جاهزية السطح، بدلاً من الاعتماد على انقضاء وقت التقريب وحده. لا يثبت ذلك محتوى البكسلات على iPhone، ويظل اختبار اللقطة مطلوبًا. [عدادات VLC 3.6](https://raw.githubusercontent.com/videolan/vlckit/3.6.0/Headers/Public/VLCMedia.h)
- تحجز كل شاشة تشغيل معرّف ملكية، وتتحقق الكتابات المؤجلة من أن جلسة الملف لم تتبدل. توقف الخروج الصوت والفيديو وتفصل السطح وتلغي إعادة المحاولة والمهام الخاصة بالعرض. تحفظ العودة من الخلفية موضع المشاهدة، وتحترم معالجة المقاطعة الصوتية إشارة الاستئناف من iOS. تبدأ مهام الترجمة واكتشاف الحلقة بالتوازي. تُحرَّر ارتباطات ملفات الترجمة بعد تبديل الحلقة أو إغلاق المشغّل.
- إعادة المحاولة التلقائية واحدة بعد ثانية عند خطأ مؤقت، ومعها الميزانية الحالية المحدودة للمحاولات اليدوية. تنتهي المهمة عند الإغلاق وإعادة التحميل. تحافظ المصادر الموقعة على الرابط الأصلي، ويظل خيار طلب مصادر حديثة متاحًا. يبقى تمرير الرؤوس مقصورًا على User-Agent العام الذي كان مقبولًا، وتُرفض الرؤوس الأخرى عند غياب عزل الأصل. حجم التخزين المؤقت وجودة الوسائط لم يتغيرا.
- «الإعدادات ← التشغيل ← تخصيص المشغّل» يوفّر Classic وModern وMinimal، واللون والحجم والتعتيم والتمويه، وحجم شريط التقدم، ومدة الإخفاء، وترتيب أزرار التشغيل المركزية وإخفاء زري التخطي، ومدة التخطي والنقر المزدوج وإيماءة السطوع، وإظهار تحكم صوت النظام المدعوم، والاهتزاز والحركة، والسرعة والاتجاه الافتراضي على iPhone ونسبة الأبعاد، والمعاينة والاستعادة. تبقى الأدوات الزمنية LTR مع RTL لبقية الواجهة. يُحترم Reduce Motion وReduce Transparency. يبقى زر التشغيل والإيقاف ظاهرًا وقابلًا للوصول. تحتفظ واجهة iPad بسياسة اتجاه النظام.
- تدعم الواجهة تخطي الوقت وصورة رقمية للوقت أثناء السحب، والمسارات الصوتية والترجمة، والحلقة السابقة والتالية، والتنقل بين الفصول عند إعلان VLC فصلاً. لا تعرض صورة مصغرة قبل التقديم أو PiP للمحرك الحالي. التحكم بالصوت عبر MPVolumeView، دون إيماءة تغير صوت النظام.
- الترجمة المدمجة والخارجية الحالية تبقى تحت إدارة VLC. احتفظنا بمحتوى ملفات SRT وVTT وASS وSSA، ويمكن تفضيل العربية أو الإنجليزية. خلفية النص ولونها وعتامتها والحدود ولونها والظل تمثل خيارات FreeType التي تُطبّق عند فتح الوسيط التالي أو عند إعادة تحميله مرة واحدة بأمر التطبيق. يشمل العرض الحجم ولون النص والموضع والتوقيت. يبقى التوقيت قابلاً للتعديل أثناء التشغيل. معاينة SwiftUI تقريبية، وتحتفظ المسارات المنسقة عبر libass بتنسيقها. لم نعرض اختيار خط لم يُتحقق من توفره لدى VLC على iOS. [خيارات FreeType في VLC 3](https://github.com/videolan/vlc/blob/3.0.x/modules/text_renderer/freetype/freetype.c) · [معالجة ASS وSSA](https://github.com/videolan/vlc/blob/3.0.x/modules/codec/libass.c)

## Infuse والخصوصية

يدعم Firecore التدفق الاختياري من Infuse 8.4.7 عبر مخطط عنوان يرسل عنوان الوسيط، واسم الملف والترجمة الخارجية وموضع الاستئناف اختياريا. يحمل استدعاء النجاح آخر رابط وموضعًا بالثواني. لم ندخل تكاملًا إنتاجيًا بعد رفض مراجعة الأذونات لمسار تمرير روابط قد تكون حساسة. لا توجد قائمة أو كتابة لمخطط URL في هذه الدفعة. عند مراجعة التكامل مرة أخرى يلزم تحديد روابط الوسائط والترجمات التي يمكن للمستخدم اختيار إرسالها صراحة، والحفاظ على الروابط الموقعة أو المتطلبة للرؤوس داخل Harbor عند غياب مسار مصرح به. [واجهة Firecore الرسمية](https://support.firecore.com/hc/en-us/articles/215090997-API-for-Third-Party-Apps-Services)

## التشخيص والتحقق

يبلغ التقرير عن اسم المحرك وزمن الاختيار حتى أول إطار وزمن فتح المحرك، ومدة الجلسة وعدد فترات التخزين المؤقت ومدتها، والأبعاد والرموز التي أعلنها VLC للترميز، والإطارات المفقودة حين يتوفر عداد VLC، وفئة الخطأ وعدد المحاولات، والذاكرة قبل التشغيل وأعلى عينة كل خمس ثوانٍ وبعد الإغلاق، وفارق عداد توقف الخيط الرئيسي. تبقى الذاكرة قياسًا للعملية كلها، لا للمشغّل وحده. لا توجد علامة موثوقة لنوع فك الترميز النشط على الجهاز في هذا المسار. يُترك اختيار التسريع لـVLC على الجهاز، بينما يبقى التسريع معطّلاً في المحاكي وفق الإعداد السابق.

| الفحص | النتيجة الفعلية |
| --- | --- |
| Windows والفحص الساكن | تحليل 19 ملف Swift، و593 مفتاحًا لكل لغة، و140 دالة اختبار، ونجاح `git diff --check`. حافظنا على كل أسماء الاختبارات الموجودة. |
| خادم وسائط الحلقة المحلية وFFmpeg/FFprobe | فُكّت ثانيتان من H.264 وAAC لكل من MP4 وMKV وHLS وDASH. كُشف مسار SubRip في MKV. ثبت مسار MKV الموقَّع وإعادة توجيهه وتحققت استجابات 206 و416 و403. هذا فحص لوسائط الاختبار والخادم على Windows. |
| Xcode وXCTest والمحاكي وiPhone | بانتظار تشغيل المستخدم اليدوي. لم تُجرَ مقارنة أداء رقمية أو تُنتَج IPA في هذه الدفعة. |

بعد Harbor Full Build، قارن زمن أول إطار في الحالة الباردة والدافئة على الجهاز والشبكة والمصدر نفسهما في `bb0d721` ثم الالتزام الجديد. سجّل الوسيط والقيم المئينية وعدد إعادات المحاولة، وصوّر الإطار الفعلي مستقلًا عن العدادات. استخدم Instruments Time Profiler وAllocations لتكرار فتح وإغلاق المشغّل، وكرّر الاختبار بعد قطع الشبكة واستعادتها وبعد تداخل مكالمة أو رنين. تحقّق من الحلقة السابقة والتالية والاستئناف ومزامنة الترجمة والصوت، وحفظ التفضيلات وعزلها، ولوحة الإعدادات والرئيسية.

اختبر على iPhone مدعوم بـiOS 16 وعلى جهاز أحدث يتوافق مع قدرات العرض المطلوبة. شغّل عينات مصرح بها من MP4 وMKV وMOV وWebM وMPEG-TS وHLS وDASH بترميزات H.264 وHEVC وAV1 وVP9، وصوت AAC وAC3 وE-AC3 وDTS وFLAC. قسّم 4K وHDR10 وHDR10+ وDolby Vision حسب الجهاز والشاشة والترميز والـprofile المستخدم. توثّق النتيجة لكل عينة بشكل مستقل. اختبر SRT وASS وSSA وVTT المدمجة والخارجية، بما فيها أسطر عربية وإنجليزية مختلطة. راجع التوافق العملي مع RTL وReduce Motion وReduce Transparency وVoiceOver، وأعد الاختبار على iPad. لا تستنتج دعم جهاز من فك H.264/AAC على Windows.

## ملفات المرحلة

- ملفات جديدة: `PlaybackEngine.swift` و`PlayerCustomization.swift` و`PlayerCustomizationView.swift` و`SubtitleStyleControls.swift`.
- ملفات التشغيل: `VLCPlayerController.swift` و`PlayerScreen.swift` و`PlayerHostView.swift` و`PlayerControlsView.swift` و`PlayerOptionsSheet.swift` و`PlayerPreferences.swift` و`PlaybackDiagnostics.swift` و`PlaybackAnalyticsSession.swift` و`HarborPlaybackActivity.swift`.
- نقاط الدخول والموارد: `HarborFixture.swift` و`StreamsSheet.swift` و`SettingsView.swift` وملفا `Localizable.strings`.
- الاختبارات: `ExperienceUpgradeTests.swift` و`PerformanceNavigationUITests.swift` و`PlaybackFixtureTests.swift`. لا ملفات محذوفة.
