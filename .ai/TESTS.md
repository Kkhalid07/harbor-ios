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
