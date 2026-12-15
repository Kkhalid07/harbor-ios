## Harbor Final UI Polish & Profile Experience

## Harbor Native P2P

Windows binding 2.0.15 loopback only, two local peers with project fixtures. First attempt timed out after the window finished and disconnected the peer. After adjusting close_redundant_connections and min_reconnect_time, verified MP4 magnet and MKV file reads at first, last, then second piece before completion. This does not test the iOS 2.0.16 bridge or VLC.

Static verification for the iOS 2.0.16 stage: `git diff --check` clean; 692 localization keys in each language with all new P2P keys present; libtorrent 2.0.16, try_signal, Boost 1.87 and OpenSSL 3.5.9 APIs/symbols checked against pinned fetched headers, including OpenSSL `build_libs` producing `libssl.a`/`libcrypto.a` in its source build root; `bash -n` passed for `scripts/build-p2p.sh` and `.github/scripts/ios-ci.sh` using Git Bash; workflow triggers inspected and unchanged. These are Windows static checks only. Swift type-checking, XCTest, native iOS compilation, simulator/device runs, VLC playback, and archive/IPA output remain unverified.

Archive failure evidence from `archive_harbor__unsigned_.log`: Xcode 26.3 archive reached the P2P build phase, verified pinned sources/checksums, configured and built OpenSSL 3.5.9, then CMake found OpenSSL/Boost and failed with `CMake Error at CMakeLists.txt:13 (message): HTTPS support is required`. Root cause was the parent-scope check of `OpenSSL::SSL` (imported target only visible inside the libtorrent subdirectory). Fixed by calling `find_package(OpenSSL REQUIRED)` before `add_subdirectory`; `bash -n` and `git diff --check` pass after the fix. No local Xcode archive was run; the next archive result is pending the user's machine.

## الحركة واستقرار التشغيل وتنظيف الإعدادات

على Windows اجتاز 45 ملف Swift معدلًا الفحص النحوي. تطابق 633 مفتاحًا فريدًا لكل لغة. جُردت 148 دالة اختبار، مع استبدال حالات المعالج بخطوات التنقل والترحيل وإضافة حالتين. نجح git diff --check وفحص مسارات المعالج المحذوفة وترتيب الاستدعاءات والحواجز في المصدر وملفات YAML وactionlint وفحص bash -n لثلاثة سكربتات. هذه فحوص محلية فقط. لم يتوفر swiftc أو Xcode، ولم تُشغّل XCTest أو المحاكيات أو الأرشفة أو اختبارات الصوت والقياسات على جهاز. لا تشغيل سحابي.

## إصلاح ترجمة لوحة الترجمة في Release

اجتاز `git diff --check` والتحليل النحوي لـ23 ملف Swift ومطابقة 651 مفتاحًا بين العربية والإنجليزية وجرد 146 دالة اختبار. اجتاز فحص actionlint المسارين وفحص Bash ثلاثة سكربتات. قارن نموذج Python قواعد الفرز في 16,384 زوجًا و32 حالة فلترة، وتحقق من تطابق بقية أقسام اللوحة المعنية. هذه فحوص محلية ساكنة ومقارنة منطقية. لا يتوفر Swift/Xcode أو SDK الخاص بـiOS على Windows، لذلك لم يُنفذ فحص أنواع Swift أو XCTest أو أرشفة Release. لم يُشغّل بناء سحابي.

## Harbor Advanced UI, Player Responsiveness & Subtitle Experience

اجتاز التحليل النحوي 23 ملف Swift، وتطابقت 651 ترجمة في كل لغة، و`git diff --check`، واجتاز كلا مساري GitHub Actions فحص actionlint وثلاثة سكربتات فحص Bash. جرد 146 دالة XCTest بعد إضافة اختبارات تفسير الجمل، والاستيراد المقيد، وخط الوقت المتفائل، مع تحديث معرض الواجهة. قرأ FFprobe على Windows توقيت عينات SRT وVTT وASS وSSA مستقلاً. لم تتوفر ترجمة Swift أو Xcode أو تشغيل XCTest على Windows. لم يتغير سير البناء ولم يُشغّل أي بناء سحابي.

## إصلاح ترجمة HarborPlaybackActivity في الأرشفة

تحليل 27 ملف Swift من مرحلتي المشغّل والحركة والإصلاح نحويًا، ومطابقة 623 مفتاحًا لكل لغة، وجرد 143 اختبارًا، وفحص تطابق منطق ملف ملكية التشغيل قبل وبعد إضافة Foundation. توسع اختبار XCTest القائم ليغطي تكرار البدء لنفس المالك ورفض الإنهاء المتأخر من المالك السابق. اجتاز `git diff --check` وactionlint لكلا مساري GitHub Actions و`bash -n` لثلاثة سكربتات. بقي شرط iOS 26 للشريط الزجاجي وشرط iOS 17 لإكمال الحركة مع بديل iOS 16. لم يتوفر `swiftc` أو `xcodebuild` في Windows، لذلك لم يُنفذ فحص أنواع Swift أو XCTest أو أرشفة iOS محليًا.

## Harbor Interface Redesign & Advanced Motion Experience

اجتاز التحقق الساكن تحليل صياغة 13 ملف Swift وتطابق 623 مفتاحًا فريدًا في كل لغة و`git diff --check` مع التحقق من بقاء iOS 16 ومحفّزات البناء على حالها. جرد 143 حالة مقارنة بـ140، منها حالتا وحدة لترحيل إعدادات المشغّل والمظهر وحالة واجهة لتكرار فتح الإعدادات والمنتقي. حُدّث معرض XCTest لالتقاط العودة من كل منهما. لم نُشغّل Xcode أو XCTest أو المحاكي أو بناءً خارجيًا. تبقى لقطات المحاكي والأداء الفعلي والتوافق البصري والتحقق من الرجوع بالسحب داخل الإعدادات معلقة على بناء المستخدم.

## Harbor Playback Engine Migration & Player Customization

نجح التحليل النحوي الساكن لـ19 ملف Swift، وتطابقت 593 ترجمة في كل لغة، واجتاز `git diff --check` وفحص حد iOS 16 ومشغلات البناء. جرد 140 دالة اختبار مقابل 136. أضيفت حالات لعزل الإعدادات وترحيلها وملكية الجلسة واحتساب التخزين المؤقت وإيقاف الفيديو وتقديمه واستئنافه وإعادة فتحه. على Windows تحقّق FFmpeg محليًا من فك ثانيتين من الفيديو والصوت لكل من MP4 وMKV وHLS وDASH، وتحقق FFprobe من مسار SRT في MKV. تأكدت إعادة التوجيه والطلبات الجزئية واستجابات 206 و416 و403. هذا فحص لوسائط الاختبار والخادم المحلي. لم تُنفّذ اختبارات Xcode أو المحاكي أو الجهاز، ولم يُنتج IPA في هذه الدفعة.

## Harbor Stability Fixes & Simplified Profile Experience

اجتاز الفحص الساكن تحليل 13 ملف Swift نحوياً، ومطابقة 544 مفتاحًا فريدًا في كل لغة، وفحص إعدادات iOS 16 ومشغلات البناء، و`git diff --check`. جرد المصدر 136 دالة اختبار مقارنة بـ132 عند `75e75cb`. استُبدلت حالة فتح المعالج تلقائيًا بحالة فصل التنبيه عن حالة الإعداد اليدوي، وأُضيفت أربع حالات تشمل ترحيل الملفات القديمة وعزل التنظيف والتحرير وإلغاء الحذف والعودة من الخلفية. حُدّثت حالات الإعدادات لتغطية الفتح المزدوج ومسار الأقسام واستعادة موضع التمرير، وحالة إنشاء الأفلام والأنمي لتغطية التنبيه والرابط المباشر وخيار لاحقًا والتشغيل مجددًا. بقيت حالات الفيديو والصوت والاتجاه. لم تُشغل الاختبارات أو Xcode أو بناء خارجي لهذه الدفعة. بقي التحقق من استجابة الواجهة وVoiceOver وReduce Motion والأداء الفعلي على الجهاز.

اجتاز التحليل النحوي عشرة ملفات Swift. تطابقت 536 خانة لكل لغة. حُفظت حالات الاختبار السابقة وأضيفت خمس، فأصبح الجرد 132. اجتاز git diff --check. ترجمة Xcode وتشغيل XCTest والمحاكي والتجربة الفعلية بعد 0b4a710 ما زالت بانتظار تشغيل المستخدم اليدوي.

## Harbor UI & UX Refinement

فحص Tree-sitter 27 ملف Swift. تطابقت 534 ترجمة في كل لغة، واجتاز git diff --check. بقيت اختبارات الوظائف الحالية مع استبدال حالة نغمة الإقلاع المحذوفة باختبار غياب موردها، وأضيفت فحوص سياسة الشاشة والخط وآخر بطاقة والتنقل. لم يُشغّل Xcode أو XCTest أو Codemagic بعد تعديلات المرحلة.

## متابعة فشل اختبارات Codemagic UI

بناء Codemagic المرفق على a0f57f4 ترجم التطبيق والاختبارات؛ نجح 102/102 اختبار وحدة و19/22 اختبار واجهة. سجل XCTest أربع نتائج فشل في ثلاث حالات. محليًا اجتازت ثمانية ملفات تحليل الصياغة، وتطابقت قائمة الاختبارات قبل وبعد. خادم الوسائط المحلي أعاد 206 و416 الصحيحين وإعادة توجيه MKV وقائمتي HLS وDASH. اجتاز git diff --check. لم يُشغّل Xcode أو XCTest بعد الإصلاح.

## إصلاح ترجمة اختبارات TMDB في Codemagic

توقّف تشغيل Codemagic الذي أبلغ عنه المستخدم عند ترجمة HarborTests. قارن الفحص المحلي 19 ملفًا من هدفي الاختبارات بالقائمة الأصلية، وراجع المطابقات المرجعية السبع لبروتوكولات TMDB وتواقيع خدمات المراحل الثلاث. لم يضف Tree-sitter أي بلاغ نحوي، وله بلاغ سابق في CoreBehaviorTests.swift. اجتاز git diff --check. لم تتوفر ترجمة Xcode أو تشغيل XCTest محليًا.

## Codemagic manual backup build

Passed local validation against the official Codemagic JSON schema, actionlint 1.7.12 for ios.yml and release.yml, Bash syntax for shared and Codemagic scripts, YAML parity for the GitHub workflow after replacing inline bodies with shared calls, and static Fast/Full ordering and manual-trigger checks. The simulator selector chose a supported iPhone and iPad and ignored a fixture runtime above the SDK. The playback ZIP SHA-256 and archive entries passed. Xcode builds, XCTest, artifact generation and device installation remain unverified.

## تنويع Build Runner للبناء اليدوي

اجتاز actionlint 1.7.12 سيرَي العمل، وBash فحص صياغة 16 خطوة، ونجحت 5 حالات Python لاختيار المحاكي و6 حالات Bash بمحاكاة أدوات الخادم. git diff --check ناجح. لم يُجر بناء Xcode أو تشغيل GitHub Actions.

## واجهات الإعداد السريع وإدارة تجربة الملف

Tree-sitter فحص 125 ملف Swift. بقيت ملاحظات raw strings في CoreBehaviorTests.swift غير المعدل. تطابقت 528 ترجمة لكل لغة. اجتاز git diff --check وبقي iOS 16. أضيفت ProfileExperienceTests وProfileQuickSetupUITests. لم يُشغّل Xcode أو XCTest أو أي Workflow.

## مسودة إعداد الملف واعتماداته المشتركة

أضيفت خمس حالات XCTest لعزل المسودة والمشاركة والحذف واستعادة الحالة وفشل التحقق وتبديل الملف. الفحص الساكن فقط متاح في بيئة Windows.

## اعتمادات المزودين والتحقق اليدوي من TMDB

حلل Tree-sitter 119 ملف Swift. لم تظهر مشكلات في التعديلات؛ بقيت ملاحظات raw strings لملف قديم دون تعديل. تطابقت 471 ترجمة لكل لغة وبقي دعم iOS 16. أضيفت اختبارات XCTest للسجل والترحيل ومشاركة المفتاح وحذف الملف وفشل Keychain والتبديل وفشل المصادقة والشبكة واستجابة TMDB. لم تتوفر أدوات XCTest في Windows ولم يُشغّل Workflow.

## سجل المزودات وسياسة كل ملف

أضيفت حالات XCTest للسجل والأولويات والاحتياطي وترحيل مخطط 1. لم يشغل Xcode أو XCTest. git diff --check محليًا.

## مراجعة عزل إعدادات المرحلة الأولى

رُوجعت حالات الترحيل والعزل من المرحلة السابقة. git diff --check محليًا. لم تتوفر أدوات Swift أو Xcode أو WSL.

## تنفيذ المرحلة الأولى من Harbor Profile Experience System

اجتاز التحليل النحوي 14 ملف Swift جديدًا أو معدلًا. تطابقت 439 ترجمة لكل لغة. تحقق إعداد iOS 16 واجتاز git diff --check، ولم تتغير الاختبارات القائمة سوى إضافة حالة UI جديدة. أضيفت خمس حالات XCTest للترحيل والحفظ والعزل وإعادة المحاولة دون الكتابة فوق السجل والتوافق. لم تُشغّل ترجمة Xcode أو XCTest أو محاكٍ أو Workflow.

## خطة Harbor Profile Experience System

مرحلة وثائق. راجعت مسارات الكود ومصادر المزودات. تحقق عقد AniZip واتفاقية MAL معلق. لم تُشغّل اختبارات أو بناء.

## إصلاح أرشفة Swift بعد aa0a96b

شُخّصت ست رسائل ترجمة فريدة في سجلي البناء والأرشفة. اجتاز الملفان محلل صياغة Swift وgit diff --check. لم تُشغّل ترجمة Xcode أو XCTest أو أي Workflow. اختبار animeGenreOption السابق محفوظ.

## مراجعة متابعة 2026-12-14 بعد 641a2df

اجتاز git diff --check. مطابقة 439 مفتاحًا فريدًا لكل لغة، وفحص iOS 16 وملفات سير العمل، ومراجعة أنماط مفاتيح شائعة في الأسطر المضافة. حلّل Tree-sitter 108 ملفات Swift ولم يبلغ عن خطأ في الملفات المعدلة؛ أبلغ عن صيغة raw strings في CoreBehaviorTests.swift الموجود بالحالة نفسها عند 641a2df. تعذّر فحص YAML باستخدام ملحق Tree-sitter المحلي؛ قورنت ملفات البناء بـ641a2df ووجدت مطابقة، وراجعت شروط التشغيل يدويًا. فحص واحد لـNode انتهى بعطل عند الخروج؛ أعيد التحليل في جلسة Node الدائمة وأعاد النتائج المذكورة. لم يُشغّل Xcode أو XCTest أو الجهاز أو Workflow. لا توجد لقطات جديدة أو IPA لهذا الالتزام.

## Project profile discovery and library results off the main actor

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Read persisted library snapshots away from the main actor

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Keep anime episode identifiers through the detail route

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Use verified weekly anime results and avoid repeated date parsing

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Select and apply user-installed fonts with the iOS picker

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Unify the startup and in-app profile chooser layout

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Rebuild provider cards with bounded glass lighting

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Validate native torrent inputs and single HTTP byte ranges

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Preserve compatible anime catalog sources across browsing tabs

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Move catalog projection off the tab navigation path

اجتاز git diff --check. لم يُنفَّذ Xcode أو XCTest أو أي Workflow. تفاصيل الاختبارات المضافة في سجل المرحلة.

## Record static verification and manual-build handoff for anime update
اجتاز التحليل النحوي 106 ملفات Swift، وتطابقت 436 ترجمة لكل لغة، وفُحص XcodeGen وiOS 16 وgit diff --check. راجعنا نطاق المتغيرات في الدوال المعدلة يدويًا. الرفع إلى الفرع الحالي لا يطابق محفزات main أو وسوم الإصدار. لا بناء أو اختبار. التحقق الفعلي من السرعة والشريط وحركة البطاقات والخط ينتظر الجهاز.

## Preserve verified anime recommendations and stop offscreen card motion
تبقى توصيات الأنمي المستمدة من الصفوف المصفاة متاحة دون توسيعها إلى أعمال Animation عامة. بوابة ظهور البطاقة توقف الحركة عند خروجها بالإضافة إلى الطاقة المنخفضة والمشغل. مراجعة المسارات: يوجد Safe Area سفلي واحد في RootView وحقل البحث داخل الصفحة، ولا توجد searchable نظامية، ولم يثبت بصريًا بعد اختفاء الشريط على الجهاز. أُدرج تقرير P2P في هذا الالتزام.

## Document P2P feasibility and verify anime catalog declarations
دراسة P2P في docs/P2P-FEASIBILITY.md تشمل توافق iOS وVLC والقطع والتقديم والذاكرة والترخيص والعنوان الظاهر والاختبار القانوني. تمت مراجعة شروط AniList ولم يُدمج: منع التخزين الاحتياطي، قيود المنافسة وضرورة مطابقة المعرفات. خط ثمانية الحالي يتفحص ما يستطيع UIKit رؤيته؛ لا توجد قدرة استعراض خطوط مضافة ولا اختبار على جهاز عليه الخط. لا بناء.

## Prioritize explicitly declared anime addon catalogs
تعطى الأولوية لكتالوج النوع الصريح أو التسمية الصريحة أو مرشح النوع Anime المعلن قبل اقتطاع الصفوف. لا يكفي Animation وحده ولا تُعدّل معرّفات الإضافة. يحتفظ نموذج الرئيسية بملف الأنمي عبر تبديل التبويبات ويتجنب بدء تحميل آخر إن كان جاريًا. لم يُشغّل بناء أو اختبار.

## Show anime loading separately from empty catalogs
تفصل شاشة الأنمي بين غياب النتائج والطلب الجاري في الرئيسية وتبويبي الأفلام والمسلسلات. نتائج الفحص الساكن: 106 ملفات Swift، 436 مفتاح ترجمة لكل لغة، iOS 16، وgit diff --check. بقي تشغيل P2P والتحقق البصري والقياس على الجهاز؛ لا رفع أو بناء.

## Distinguish bare torrent sources and cover anime catalog queries
أضيف اختبار مرشحي الأنمي وإعادة استخدام نتيجة ناجحة ومسحها عند إزالة المفتاح، واختير إظهار إعداد TMDB إذا فرغ ملف الأنمي بلا مفتاح. تظهر رسالة صريحة للتورنت دون رابط مباشر؛ لم يُضف محرك BitTorrent أو خدمة وسيطة. لم يشغّل أي بناء أو اختبار.

## Reduce cinema transition work and animate streaming-card lighting
حُصرت حركة هندسة الإعدادات في الانتقال منها وإليها، وخُفّض تزامن الكتالوج إلى أربعة طلبات. أضيفت حواف وتدرج ضوئي بألوان المزوّد مع حركة واحدة مضبوطة خارج المشغل. نتائج TMDB المصفاة مرتبة بالشعبية فلا تُسمّى أسبوعية. P2P لا يزال غير مدعوم؛ المحرك الحالي يستقبل روابط الفيديو ولا ينزّل أجزاء تورنت. لا بناء أو رفع.

## Populate anime tabs from an explicitly filtered catalog
سبب الفراغ المحتمل أن TMDB يحوّل النوع إلى movie أو series وتصنيف الرسوم إلى Animation، ثم تُسقطه تصفية Anime النصية. أضيف مصدر منفصل للأفلام والمسلسلات بشرطي الرسوم وكلمة الأنمي المحددة مع الإبقاء على نوع المحتوى الأصلي للحلقات. أُزيل searchable النظامي من الكتالوج العام واستُبدل بحقل Harbor خارج المكتبة لتفادي شريط البحث السفلي المكرر. TMDB يتطلب مفتاحًا أو إضافة تقدم أنمي صريحًا. لا بناء.

## Fix profile selection toolbar scope compilation error
السجل الذي أبلغ عنه المستخدم logs_133053351004.zip يذكر cannot find onSelection in scope في السطر 290 قبل تنفيذ XCTest. نجح git diff --check والتحليل النحوي لـ106 ملفات Swift والتحقق من تطابق 434 مفتاحًا والترجمات وXcodeGen وiOS 16، وفحص نطاق onSelection وأزرار المحرّر ومشغلات سير العمل. لم يُشغّل البناء أو الاختبارات بعد الإصلاح.

## Record static verification and manual build handoff
اجتازت الفروق git diff --check، والتحليل النحوي 106 ملفات Swift، وتطابق 434 مفتاحًا لكل لغة، وتحليل XcodeGen مع iOS 16. فُحصت أنماط الأسرار في الفروق. GitHub Actions: ios.yml على main أو تشغيل يدوي، وrelease.yml على وسوم v فقط. لا بناء ولا XCTest أو لقطات فعلية. اختبار الشريط الرمادي والحركة وظهور خط مثبت ينتظر البناء اليدوي والجهاز.

## Sample memory after profile activation and player teardown
تُسجل عينتان خفيفتان بعد تنشيط الملف وإغلاق المشغل دون ناشر مستقل. لا تستأنف تحميلات الخلفية حتى يُطلب إيقاف VLC وتحرير استخدام الترجمة. العينة تؤخذ بعد إجراء الإغلاق البرمجي ولا تثبت تحرير العتاد بلا قياس الجهاز.

## Cover settings category navigation and localize the new controls
عُدّلت اختبارات الوصول للتشخيصات وفق الفهرس الجديد، وأضيف معرض لقطات الصفحات بالعربية والإنجليزية للاستخدام عند البناء اليدوي. لم يشغل أي اختبار أو محاكٍ ولم تُنتج لقطات. حافظة المرفق تحتوي الملف النصي وحده.

## Use discoverable installed fonts and expose profile addon controls
يبحث Typography عبر UIFont عن عائلة ثمانية Sans المتاحة ويستخدم أسماء PostScript التي يعيدها النظام مع Dynamic Type، وإلا يعرض خط النظام. لم تُضمّن ملفات أو تُرفع. لا يوجد جهاز عليه الخط للتحقق. واجهة الإضافات تعرض التفعيل عبر Toggle والاستيراد الصريح من الحساب.

## Rebuild the profile chooser with a responsive circular grid
أصبحت الصور والإضافة دوائر 104 نقطة تقريبًا مع عمودين للمساحة المدمجة وشبكة متكيفة للأجهزة الأوسع. بقي شعار Harbor والخلفية السوداء والخيارات الحالية للصور. أضيف إيقاف حركة الخدمات مستقلًا. صورتا المرجع غير متاحتين كملفين في الرسالة؛ استُخدم الوصف النصي.

## Replace the settings list with lazy category destinations
الإعدادات الآن فهرس قصير مع 11 صفحة، وإزالة عنصر List مجمّع الصفري من الجذر باستخدام ScrollView وخلفية سوداء بلا مؤشر. تظل تفضيلات المشغل والترجمة في PlayerPreferences وتُحفظ بالمفاتيح نفسها. مسح المؤقتات يتجنب ترجمات قيد التشغيل. السبب المرئي الدقيق للشريط يحتاج تأكيدًا من الجهاز.

## Defer tab pruning and sample activation without publishing
بُني الفرع من f79cdce للحفاظ على إيقاف الصور أثناء التشغيل. فحص RootView كشف إزالة جذور التبويبات على مسار النقر؛ نُقلت لما بعد تنشيط الاختيار مع إلغاء العمل القديم. سجل التشخيص آخر عينة تنشيط وذاكرة قبل وبعد بلا نشر تغيرات عامة. تنشيط مهمة SwiftUI ليس قياس إطار مرئي ولا توجد قياسات جهاز.

## Pause streaming artwork work during playback and backgrounding
كان بدء الفيديو يوقف حركة الخلفية فقط بينما قد تستمر طلبات الشعارات والصور. أصبح صف الخدمات يوقف تحميل الصور والشعارات والخلفيات أثناء المشاهدة وفي الخلفية. تحفظ نتيجة عدم توفر خلفية لمنع إعادة طلبها من جديد عند عودة العرض، وتظل الأخطاء قابلة لإعادة المحاولة. الالتزام 4219e5c موجود بالفعل في origin. لا بناء أو XCTest أو رفع لهذه المرحلة.

## Observed UI test failures at 3632bc8 and static checks after the fix
وفق سجل البناء logs_132999597028.zip نجحت ترجمة Swift و76 اختبار وحدات و14 من 16 اختبار واجهة، وفشل testSignedInDesignNavigationShowsPrimaryScreens عند التحقق من تحديد تبويب الإعدادات بعد اختفاء الشريط السفلي، وفشل testSettingsReturnControlRestoresHomeAndTabBar في العثور على harbor.settings.return.home لأن معرّف الحاوية استبدله بمعرّف harbor.settings.header وظهر الزر بنص Home. بعد الإصلاح: git diff --check نظيف، وتوازن الأقواس في الملفات الثلاثة المعدلة، ووجود معرّف مستقل للرأس وآخر للزر، ومراجعة مسار الاختبارين يدويًا. لم يُشغّل XCTest أو محاكٍ هنا، وهذه نتائج ساكنة لا تُعد دليل تشغيل.

## Static verification for performance, navigation, and app size changes
جرى git diff --check دون أخطاء مسافات، وتوازن الأقواس في ملفات Swift المعدلة، وتطابق 413 مفتاح ترجمة فريدًا بين الإنجليزية والعربية (415 سطرًا بسبب تكرار «Movie» و«Stremio account» السابقين)، وفحص نحوي لسكربت bash، وقراءة يدوية لبنية ios.yml، وفحص استخدام واجهات iOS 16 مع حجب واجهات iOS 26. أضيفت اختبارات وحدات للاحتفاظ بالتبويبات وعدّ الشبكة وإلغاء الردود القديمة ومنع تكرار الطلبات وترتيب أقسام الرئيسية وخدمات الأنمي والترجمات، واختبارات واجهة للقطات الرئيسية السينمائية والأنمي وإنشاء الملف وإدخال الصورة ومزودي البيانات والتشخيصات. لم يعمل Xcode ولا XCTest ولا محاكٍ، وهذه النتائج تحقق ساكن فقط.

## Guard metadata results across same-account profile switches
حاجز جيل يمنع نتائج إثراء قديمة من تعديل الملف الجديد حتى لو اشترك الملفان في مفتاح الحساب نفسه. يعاد اختيار الرئيسية عند تبديل الملف، وأضيف اختبار يميّز الأنمي من الرسوم المتحركة العامة. الفحوص السابقة: 97 ملف Swift و378 ترجمة لكل لغة وiOS 16 وفروق Git. لم يعمل Xcode.

## Complete the add-profile card and wire catalog retaps to navigation values
نُقل زر الإضافة إلى بطاقة داخل الشبكة، وأضيفت حركة دخول قصيرة، وربطت تفاصيل كتالوج الأنواع بقيم NavigationStack. سجل OSLog يوضح مدة بقاء المنتقي قبل الاختيار وهي تشمل زمن قرار المستخدم، وليست قياس تحميل الرئيسية.

## Verify avatar URL policy and surface optional metadata credentials
أضيف اختبار رابط HTTPS وعزل بيانات الصورة، ومُنعت إعادة التوجيه غير المشفرة، وظهر قسم المزودين مع إظهار وإخفاء مفتاح TMDB. لم يُضف مزود آخر؛ تغطية الأنمي ومطابقة المعرفات الحالية لم تُثبت على بيانات حية. لا XCTest محلي.

## Reuse cinema components for verified anime titles
تستخدم الرئيسية للأنمي نفس الواجهة والبطاقة الكبيرة والمتابعة والتبويبات مع تصفية النوع الصريح Anime. لا تُعرض بيانات مزوّدي بث عامة كخدمات أنمي. ما زال توثيق تصنيف المصادر ومطابقة الحلقات يحتاج تحققًا حيًا.

## Reselect tabs and morph the glass bar into a settings return control
أضيف حدث إعادة اختيار مستقل ومسارات قابلة للتصفير وتمرير للجذر؛ التنقل القائم على وجهة مباشرة قد يحتاج تحويلًا إلى قيم لالتقاط كل حالات الرجوع. الإعدادات تعرض زر رجوع مرتبط بحركة الشريط على iPhone، مع احترام إعداد الحركة والطاقة. لم تُختبر الحركة على جهاز.

## Refresh the profile picker and support bounded HTTPS avatars
أضيف شعار وعنوان وشبكة مربعة ومعاينة وإزالة صورة لكل ملف. يقبل مسار الصور HTTPS دون بيانات اعتماد ويحدّ الاستجابة إلى 4 MiB ويطلب صورة مصغرة 256px عبر ذاكرة الصور. فحص diff فقط.

## Limit metadata fan-out and avoid repeated profile reads during rendering
المقارنة مع 316a1ac أظهرت دفعة إثراء قد تصل إلى 60 طلبًا، وفك مجموعات Keychain لكل صف داخل الواجهة، وإمكان تكرار تحديث التوصيات عند تغيّر السجل. حُدّد التوازي بأربعة وأُخرجت القراءات من body وأضيف حد للتحديث. لم تُقَس الاستجابة على iPhone.

## Record verified multimedia IPA build and remaining coverage
نجح البناء الكامل للالتزام 5158708 في https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008 باستخدام SDK 26.2. نجح 61 اختبار وحدات و10 اختبارات واجهة وفحص iPad وفحص التنقل القديم. IPA: https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008/artifacts/16706898909 ؛ اللقطات: https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008/artifacts/16707500206 ؛ النتائج: https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008/artifacts/16706304765 . بقيت تغطية لقطات الشاشات الجديدة، موضع الصفحة وصيغ الأرشيف وEPG وقياسات الجهاز التفصيلية والتحقق الحي من الترحيل.

## Add image zoom and reading layout controls
أضيف تكبير الصور، خيار اتجاه العرض والمحور، وتغيير حجم النص. بقي حفظ موضع الصفحة وCBZ وEPUB وEPG. لا يوجد تحقق فعلي لهذه الواجهة بعد.

## Share and import selected addons between existing profiles
أضيفت واجهة مشاركة أو استيراد مجموعة مختارة بعد إنشاء الملفات مع عرض أسماء الملفات التي تحتوي الإضافة. البناء الأول 49182464393 يخص d9b181f.

## Expose privacy-safe playback diagnostics
أضيف تقرير قابل للنسخ للأزمنة المقاسة وفئة الخطأ وعدد المحاولات. لم تُقَس مدة الاتصال والتخزين المؤقت كلٌ على حدة. لا يتضمن التقرير مصادر أو بيانات اعتماد.

## Record static verification and guard profile import prerequisites
اجتاز التحليل النحوي المقارن لـ96 ملف Swift، وتطابقت 357 ترجمة لكل لغة، ونجح تحليل XcodeGen والتحقق من iOS 16 وgit diff --check. يمنع الاستيراد الصامت دون جلسة ويمنع تكرار قياس بداية الفيديو بعد الانتقال. البناء السريع والكامل محفوظان دون تشغيل؛ جاهزية Xcode والجهاز لم تُثبت.

## Add cold-start profile coverage and verify recommendation enumeration
أضيف اختبار واجهة لظهور اختيار الملفات عند بدء جلسة مسجّلة، وأزيلت إعادة تقييم مرشح التوصيات الكسول. فحص diff فقط إلى حين تنفيذ التحليل النهائي. لا بناء سحابي ولا XCTest في Windows.

## Preserve reading chapters and cover legacy profile semantics
يحفظ القارئ الفصل المختار لكل حساب وملف، ويمكن حفظ الكتاب في المكتبة، ويُلغي تحميل المستند عند مغادرة الواجهة. أضيف اختبار توافق ملفات النظام القديم واختبار النوع المخصص والقنوات. المتبقي: موضع الصفحة والتكبير وصيغ أخرى وEPG واختبار الجهاز. لا يوجد Xcode محلي.

## Centralize dynamic typography with the system fallback
تمت مراجعة https://font.thmanyah.com/licenses-en. يسمح النص بالتضمين ضمن منتج محزّم ويمنع إتاحة ملف الخط للاستخراج أو التوزيع منفصلًا. ملفات الموارد العادية داخل IPA قابلة للاستخراج؛ لذلك لم ننزّل الخط أو ننشره واخترنا الخط الديناميكي للنظام في نظام Typography مركزي للعناوين وأنماط الجسم. يبقى تجاوز الأنماط الصريحة في بعض الشاشات قائمًا.

## Animate authorized streaming backdrops with accessibility limits
استخدمت بطاقة الخدمة خلفية TMDB المربوطة بالمزوّد وKen Burns محدودًا دون فيديو، مع احترام Reduce Motion والطاقة المنخفضة وحالة العرض. لم أضف حركات عامة لكل شاشة؛ لم تُختبر الحركة على جهاز. فحص diff.

## Curate cinema home and cache profile recommendations
أزيلت صفوف الكتالوج الإضافية من الرئيسية مع بقائها في التصفح، وأضيفت التوصيات حسب أحدث إشارات المكتبة وطلبات TMDB للأعمال المشابهة مع بديل رائج. تخزين حسب الحساب والملف والتحميل في الخلفية. لا توجد نمذجة للممثلين أو اختبار ببيانات TMDB حية؛ فحص diff فقط.

## Measure first-frame startup and avoid live resume writes
أضيف قياس محلي من اختيار المصدر ونداء VLC إلى جاهزية أول إطار؛ الترجمة الخارجية مستقلة مسبقًا ولم تُجعل شرطًا للبدء. القنوات تتجاوز الاستئناف وكتابة تقدم الفيديو. لا توجد عينات قياس على iPhone، لذلك لم نغيّر التخزين المؤقت أو الجودة. فحص diff؛ XCTest غير مشغل.

## Connect specialized profiles to real addon catalogs
أضيفت واجهات كتالوج وبحث ومكتبة لفئات الإضافات المعلنة، وتبويبات خاصة بالملف، وفتح القنوات عبر المشغل وقارئ أولي للنص UTF-8 وصور PNG وJPEG من روابط مباشرة. لا يوجد دعم EPUB أو CBZ أو EPG أو حفظ موضع القراءة بعد. لم تُختبر مصادر حية أو XCTest.

## Choose profile content and addon imports
أضيف اختيار أنواع المحتوى وحفظها دون تغيير معرّفات الملفات القديمة، واستيراد الحساب أو نسخ إضافات مختارة عند الإنشاء. واجهات المحتوى المتخصصة ما زالت منفصلة عن هذا الإنجاز. فحص diff؛ XCTest غير مشغل.

## Isolate active addons and edits by profile
حفظ مجموعة الإضافات وحالتها وترتيبها في Keychain لكل ملف وحساب، وترحيل أحادي ومنع إعادة الإضافات المحذوفة ضمن التحديث الاعتيادي. تستخدم الفهارس المجموعة المفعلة. واجهة الاختيار عند الإنشاء تحتاج المرحلة التالية. فحص diff؛ لم يعمل XCTest.

## Use one Stremio session and preserve local profile libraries
أضيف حساب رئيسي واختيار عند بدء الجلسة ومكتبة محلية مع استيراد أحادي من جلسات قديمة محفوظة. فحص diff فقط؛ الاختبارات الجهازية وأنواع الملفات وإدارة الإضافات ما زالت تتطلب التنفيذ أو التحقق.

# فحوص ترقية multimedia-profiles
نتائج البناء أدناه تخص 316a1ac فقط. المرحلة الأولى تضيف تحققًا من مورد WAV عند تشغيل XCTest. Windows لا يشغّل Xcode؛ لم يُنفذ XCTest لهذه الترقية.

---

# سجل الاختبارات

## فحص المرحلة الحالية
تحقق git diff --check وقراءة بنية WAV محليًا. قياسات الاكتشاف واختبار الصوت وتشغيل XCTest تتطلب Xcode أو جهازًا.

## آخر نتيجة مؤكدة

[GitHub Actions 49172260587](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587) عند 316a1ac. اجتاز البناء Xcode 26 وiPhoneOS SDK 26.2، وخرجت حزمة iOS غير موقعة. خطوة الحزم تحققت من MinimumOSVersion 16.0 ووجود الموارد العربية والإنجليزية. نجح أرشيف التطبيق.

| الفحص | النتيجة |
| --- | --- |
| وحدات HarborTests على المحاكي | 59 ناجحًا، صفر إخفاق |
| واجهة HarborUITests على المحاكي | 9 ناجحة، صفر إخفاق |
| iPad Design Smoke | اختبار واحد ناجح |
| لقطة شريط التنقل البديل على نظام أقدم | اختبار واحد ناجح |
| VLC على المحاكي | نجح اختبار الإطار المرئي في MP4 وMKV الموقّع عبر 302 وHLS وDASH، ويتحقق من اكتشاف المسارات المطلوبة |
| التحقق المكتبي Windows | VLC 3.0.21 أخرج إطارًا وعينة PCM للصيغ الأربع. ظهر مسار ترجمة MKV واستخرجت عينته عبر FFmpeg. وهذه تجربة للمحرك المكتبي والوسائط فقط |
| مراجعة محلية | اجتاز git diff --check. تطابقت 336 ترجمة لكل لغة في فحص المرحلة، ونجح تحليل بنية Swift وXcodeGen وYAML محليًا |

[نتائج الاختبارات](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16700734969) · [اللقطات](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16702110467) · [IPA](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16701639447).

## الأعطال التي تم تتبعها

| التشغيل | السجل والنتيجة |
| --- | --- |
| [49154465747](https://github.com/Kkhalid07/harbor-ios/actions/runs/49154465747) | أُلغي بعد استبداله بالتزام يحافظ على عينة الصورة بعيدًا عن التحكم، قبل أن يُنتج نتائج |
| [49154906650](https://github.com/Kkhalid07/harbor-ios/actions/runs/49154906650) | سعة macOS ARM. الرسالة The job was not acquired by Runner of type hosted even after multiple attempts. تم اختيار Intel |
| [49156626834](https://github.com/Kkhalid07/harbor-ios/actions/runs/49156626834) | أُلغي بعد تجاوز النسخة الأحدث مرحلة XcodeGen التي كانت بطيئة عبر Homebrew |
| [49157484031](https://github.com/Kkhalid07/harbor-ios/actions/runs/49157484031) | xcodebuild exit 74 في Resolve Swift packages. السجل Could not resolve host: github.com. أضيفت إعادة محاولة محدودة لأعطال الشبكة |
| [49158115725](https://github.com/Kkhalid07/harbor-ios/actions/runs/49158115725) | نجح تنزيل الاعتمادات وحفظها. بقيت الخطوة تجمع إعداد FFmpeg وتثبيت حزم Homebrew ولم يصل التشغيل إلى Xcode. أُلغي بعد التحقق من تجهيز الوسائط الجاهزة في النسخة الأحدث |
| [49161817593](https://github.com/Kkhalid07/harbor-ios/actions/runs/49161817593) | نجحت الوحدات. تسجيل عربي فشل بعد عدم اختفاء الأدوات وعدم العثور على harbor.player.options، وفشل اختبار الإطار الأخضر عندما قاس لقطة سوداء برغم إشارة الجاهزية. أُصلحت جاهزية السطح والتحكم والقياس في 6154ad3 |
| [49169661199](https://github.com/Kkhalid07/harbor-ios/actions/runs/49169661199) | عطل YAML في إزاحة خطوة تصدير اللقطات قبل إنشاء مهمة. أصلحه 316a1ac |
| [49172260587](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587) | اجتازت الاختبارات وبُني الأرشيف ورفعت المنتجات المذكورة أعلاه |

## المتبقي

- لا يوجد تشغيل مؤكد على iPhone حقيقي أو على حسابَي Stremio فعليين. التحقق من صوت السماعة والوضع الصامت، وشعارات TMDB الفعلية في منطقة المستخدم، وتسريع العتاد، وصوت/ترجمة كل مصدر فعلي بقي للجهاز. نجاح مجموعة المحاكي لا يغطي كل مصادر الإضافات أو إعدادات الشبكة.
- لم يُشغّل Fast Build لهذه النسخة لأن الطلب كان تشغيل Full. لم يُنشر Release. استمرار دعم iOS 16 يثبته إعداد وملف الحزمة، واختبار النظام الأقدم في CI لا يعني تلقائيًا أنه كان iOS 16.
